mod challenge;
mod config;
mod logging;
mod ngwaf;
mod shield;

use crate::config::ConfigStoreExt as _;
use crate::logging::ACCESS_LOG_ENDPOINT;
use crate::ngwaf::Decision;
use fastly::{
    ConfigStore, Error, Request, Response, SecretStore,
    error::{Context as _, bail},
    http::{
        HeaderName, HeaderValue, Method, StatusCode,
        header::{CACHE_CONTROL, EXPIRES, STRICT_TRANSPORT_SECURITY},
    },
    log::Endpoint,
};
use fastly_access_log::{LogLineV1Builder, collect_request, collect_response};
use std::io::Write;
use tracing::{error, warn};
use uuid::Uuid;

// Should match the backend name in terraform
const DOCS_RS_BACKEND: &str = "docs_rs_origin";

// Should match the secret store name in terraform
const DOCS_RS_SECRET_STORE: &str = "docs_rs_secrets";
// Should match the secret item key in terraform
const ORIGIN_AUTH_KEY: &str = "origin-auth";

// Should match the dictionary name in terraform
const DOCS_RS_CONFIG: &str = "docs_rs_config";
const SHIELD_POP_KEY: &str = "shield_pop";
const HSTS_MAX_AGE_KEY: &str = "hsts_max_age";
const NGWAF_CORP_KEY: &str = "ngwaf_corp";
const NGWAF_WORKSPACE_KEY: &str = "ngwaf_workspace";
const CHALLENGE_STATUS_KEY: &str = "challenge_status";
const CHALLENGE_MAX_AGE_KEY: &str = "challenge_max_age";
const CHALLENGE_DIFFICULTY_KEY: &str = "challenge_difficulty";
const DATADOG_ENV_KEY: &str = "datadog_env";

const FASTLY_CLIENT_IP: HeaderName = HeaderName::from_static("fastly-client-ip");
const SURROGATE_CONTROL: HeaderName = HeaderName::from_static("surrogate-control");
const X_COMPRESS_HINT: HeaderName = HeaderName::from_static("x-compress-hint");
const X_FORWARDED_HOST: HeaderName = HeaderName::from_static("x-forwarded-host");
const X_ORIGIN_AUTH: HeaderName = HeaderName::from_static("x-origin-auth");
const X_REQUEST_ID: HeaderName = HeaderName::from_static("x-request-id");

// For responses we generate, they depend on the client, so nobody should cache them.
const NO_STORE: HeaderValue = HeaderValue::from_static("private, no-store");

/// Uncacheable response with the reason phrase as body, empty for unassigned status codes.
fn plain_response(status: StatusCode) -> Response {
    let resp = Response::from_status(status).with_header(CACHE_CONTROL, NO_STORE);
    match status.canonical_reason() {
        Some(reason) => resp.with_body_text_plain(reason),
        None => resp,
    }
}

pub(crate) const DATADOG_APP: &str = "docs.rs";
pub(crate) const DATADOG_SERVICE: &str = "docs.rs fastly WASM";

#[fastly::main]
fn main(req: Request) -> Result<Response, Error> {
    let config = ConfigStore::open(DOCS_RS_CONFIG);
    let datadog_env = config.get(DATADOG_ENV_KEY);

    logging::setup(datadog_env.as_deref().unwrap_or("unknown"));
    if datadog_env.is_none() {
        warn!(
            key = DATADOG_ENV_KEY,
            "missing config store entry, logs are tagged env:unknown"
        );
    }
    let datadog_env = datadog_env.unwrap_or_else(|| "unknown".to_owned());

    let request_span = tracing::info_span!("request", request_id = tracing::field::Empty);
    let _request_guard = request_span.enter();

    let mut access_log = collect_request(
        &req,
        DATADOG_SERVICE,
        DATADOG_APP,
        &datadog_env,
        Some(fastly::compute_runtime::hostname().to_owned()),
    );

    let result = handle(&config, &mut access_log, req);
    let access_log = collect_response(&mut access_log, &result);

    if let Err(err) = build_and_send_log(access_log) {
        warn!(?err, "error emitting access log");
    }

    result
}

/// Finalize the builder and log the line
fn build_and_send_log(log_line: LogLineV1Builder) -> Result<(), Error> {
    let mut endpoint = Endpoint::from_name(ACCESS_LOG_ENDPOINT);

    let serialized_log = log_line
        .build()
        .context("error building log line")?
        .to_json();

    let written = endpoint
        .write(serialized_log.as_bytes())
        .context("failed to write access log")?;

    if written != serialized_log.len() {
        bail!("short access log write: {written}/{}", serialized_log.len());
    }

    Ok(())
}

fn handle(
    config: &ConfigStore,
    access_log: &mut LogLineV1Builder,
    mut req: Request,
) -> Result<Response, Error> {
    let secrets = SecretStore::open(DOCS_RS_SECRET_STORE).expect("failed to open secret store");

    let shield = shield::Context::load(config, &secrets, &mut req)?;
    if shield.is_active() {
        // we want to differentate requests on the shield POP, that go to the origin,
        // from requests that are made between the edge POP & the shield POP.
        access_log.on_shield(Some(shield.target_is_origin()));
    }

    match req.get_method() {
        &Method::GET | &Method::HEAD | &Method::OPTIONS => {
            // for GET/HEAD/OPTIONS request, follow what the backend sends in the headers.
            // Don't apply any default when there are no headers.
            req.set_after_send(|response_candidate| {
                // By design, fastly caching happens _before_ the response ends up back in our code here.
                // (below, at `let mut response = req.send(backend)?`).
                //
                // In the case that the origin/backend doesnt contain any caching headers,
                // fastly will apply a default TTL.
                //
                // We don't want this.
                //
                // So we will check if the backend response has any caching header, and if it doesn't,
                // set the response to be uncacheable.
                //
                // If any backend wants anything to be cached, it has to set the appropriate caching
                // headers.
                //
                // Related docs:
                // https://www.fastly.com/documentation/guides/concepts/edge-state/cache/#controlling-cache-behavior-based-on-backend-response
                let has_any_cache_headers = [CACHE_CONTROL, SURROGATE_CONTROL, EXPIRES]
                    .iter()
                    .any(|header| response_candidate.contains_header(header));

                if !has_any_cache_headers {
                    response_candidate.set_uncacheable(
                        // don't record the "uncacheable" path.
                        // If set to `true`, fastly assumes the path will never be cacheable.
                        false,
                    );
                }
                Ok(())
            });
        }
        &Method::PUT | &Method::POST | &Method::PATCH | &Method::DELETE => {
            // Do not cache other methods
            req.set_pass(true);
        }
        _ => {
            return Ok(plain_response(StatusCode::METHOD_NOT_ALLOWED));
        }
    }

    // Generate the request ID at the POP receiving the client request. On
    // shield POPs, preserve the ID set by the edge POP.
    //
    // Also sets the request id on the surrounding tracing span for the request,
    // the Datadog formatter will merge the value into the log-record.
    let request_id = if shield.response_is_for_client() {
        let rid = Uuid::new_v4().to_string();
        req.set_header(X_REQUEST_ID, &rid);
        Some(rid)
    } else if let Some(rid) = req.get_header_str(&X_REQUEST_ID) {
        Some(rid.to_owned())
    } else {
        error!("shield POP received request without expected X-Request-ID header from edge POP");
        None
    };
    tracing::Span::current().record("request_id", &request_id);
    access_log.request_id(request_id);

    if shield.target_is_origin() {
        let origin_auth = secrets
            .get(ORIGIN_AUTH_KEY)
            .expect("failed to get origin auth from secret store")
            .plaintext();

        req.set_header(X_ORIGIN_AUTH, origin_auth.as_ref());
    }

    if shield.response_is_for_client() {
        let client_ip = req
            .get_client_ip_addr()
            .context("this is the client request, it should have an IP address")?;

        if let Some(ngwaf) = ngwaf::NgWaf::load(config, &secrets) {
            match ngwaf.inspect(&req) {
                Decision::Allow => {}
                Decision::Block(resp) => return Ok(resp),
                Decision::Challenge(outcome) => {
                    access_log.challenge(&outcome);
                    if let Some(resp) = outcome.into_response() {
                        return Ok(resp);
                    }
                }
            }
        }

        // Requests received from end users must not be allowed to supply
        // proxy identity headers.
        req.set_header(
            X_FORWARDED_HOST,
            req.get_url()
                .host_str()
                .context("missing hostname in request URL")?
                .to_owned(),
        );

        // https://www.fastly.com/documentation/reference/http/http-headers/Fastly-Client-IP/
        // We intentionally choose this simple header instead of X-Forwarded-For, because we only
        // need the client IP, and not all in between.
        req.set_header(FASTLY_CLIENT_IP, client_ip.to_string());
    } else {
        // On shield POPs, these values should be present, because they are set
        // by the edge POP.
        // The origin uses these values to recover the original request
        // host and client IP.
        for header in [X_FORWARDED_HOST, FASTLY_CLIENT_IP] {
            if !req.contains_header(&header) {
                warn!(
                    header = header.as_str(),
                    "shield POP received request without expected header from edge POP"
                );
            }
        }
    }

    // Send request to backend, shield POP or origin
    let mut resp = req.send(shield.target_backend())?;

    if shield.response_is_for_client() {
        // set HSTS header
        let ttl: u32 = config.get_parsed(HSTS_MAX_AGE_KEY).unwrap_or(31_557_600);

        resp.set_header(STRICT_TRANSPORT_SECURITY, format!("max-age={ttl}"));
    }

    // enable dynamic compression at the edge
    // https://www.fastly.com/documentation/guides/concepts/compression/#dynamic-compression
    //
    // We always set this header, assuming it can also help optimizing the transfer between
    // the edge & shield POPs.
    resp.set_header(X_COMPRESS_HINT, "on");

    Ok(resp)
}
