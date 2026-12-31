//! Proof-of-work browser challenge, triggered by NgWaf rules.
//!
//! Fastly's own client challenges don't support Compute services.
//!
//! NgWaf rules block suspicious requests with a special status code. Instead of the
//! block, browsers get a page with a small puzzle, see [`Challenge`].

mod solution;
#[cfg(test)]
pub(crate) mod testing;

use self::solution::{Solution, Token};
use crate::{NO_STORE, config::ConfigStoreExt as _, plain_response};
use cookie::Cookie;
use fastly::{
    ConfigStore, Request, Response, SecretStore,
    http::{
        HeaderName, Method, StatusCode,
        header::{ACCEPT, CACHE_CONTROL, CONTENT_SECURITY_POLICY, COOKIE},
    },
};
use hmac::{Hmac, KeyInit as _};
use sha2::Sha256;
use std::{
    net::IpAddr,
    time::{Duration, SystemTime},
};
use tracing::warn;

// Should match the secret item key in the secret store
const CHALLENGE_SECRET_KEY: &str = "challenge-key";

// https://developer.mozilla.org/en-US/docs/Web/HTTP/Reference/Headers/Sec-Fetch-Mode
const SEC_FETCH_MODE: HeaderName = HeaderName::from_static("sec-fetch-mode");

// The `__Host-` prefix prevents other subdomains from setting this cookie.
const COOKIE_NAME: &str = "__Host-docs-rs-challenge";

// Shorter keys could be guessed offline, a token is a MAC over a known IP and expiry.
const MIN_KEY_LEN: usize = 32;

// Edge POPs sign and check with their own clocks.
const CLOCK_SKEW: Duration = Duration::from_secs(5 * 60);

// For clients that can't show the challenge. Differs from the body of other WAF blocks.
const DENIED_BODY: &str = "Too many requests, browser challenge required\n";

const PAGE: &str = include_str!("../../templates/challenge.html");

/// What happens to a request that triggered the challenge.
#[expect(clippy::large_enum_variant, reason = "we only create one per request")]
pub(crate) enum Outcome {
    /// Valid solution, the request is allowed.
    Solved,
    /// We send the challenge page.
    Challenged(Response),
    /// Not a page load, or no secret, so we send a plain 429.
    ///
    /// 429, because crawlers retry these later, instead of dropping the page.
    Denied,
}

impl Outcome {
    /// The response for the client, `None` when the request is allowed.
    pub(crate) fn into_response(self) -> Option<Response> {
        match self {
            Outcome::Solved => None,
            Outcome::Challenged(resp) => Some(resp),
            Outcome::Denied => Some(
                plain_response(StatusCode::TOO_MANY_REQUESTS).with_body_text_plain(DENIED_BODY),
            ),
        }
    }
}

/// For the access log.
impl From<&Outcome> for &'static str {
    fn from(outcome: &Outcome) -> Self {
        match outcome {
            Outcome::Solved => "solved",
            Outcome::Challenged(_) => "challenged",
            Outcome::Denied => "denied",
        }
    }
}

/// Creates the puzzles and checks the solutions.
///
/// Think of a ticket: we stamp it with our secret key, for one IP and until a certain
/// time. The browser has to find a number that fits the ticket. That takes many tries, but
/// we can check it with one.
///
/// In detail:
///
/// 1. We send a page with a token, `<expires>.<mac>`. The MAC is an HMAC over the client
///    IP and the expiry, so only we can create tokens, and each one works for a single IP.
/// 2. `solve()` in `templates/challenge.html` counts up a nonce until
///    `sha256("<expires>.<mac>.<nonce>")` starts with `difficulty` zero bits. With 16 bits
///    that takes about 65,000 tries on average.
/// 3. The page stores `<expires>.<mac>.<nonce>` in a cookie and reloads.
/// 4. We recreate the token from the cookie's expiry and the client IP, compare it, and
///    check the zero bits with a single hash.
///
/// Everything we need is in the cookie, so we don't have to store anything.
pub(crate) struct Challenge {
    /// HMAC with our secret key, cloned for each token.
    mac: Hmac<Sha256>,
    /// How long a solved challenge is valid.
    max_age: Duration,
    /// Required leading zero bits. Each additional bit doubles the work for the client.
    /// Keep it at 20 or below: slow phones already need about half a minute for that,
    /// and much higher values lock everybody out.
    difficulty: u32,
}

impl Challenge {
    /// The secret is the on/off switch: without it, we return `None` and log nothing.
    ///
    /// Also returns `None` for a secret that is too short and for missing or invalid
    /// settings, with a warning.
    pub(crate) fn load(config: &ConfigStore, secrets: &SecretStore) -> Option<Self> {
        let key = secrets.get(CHALLENGE_SECRET_KEY)?.plaintext();
        if key.len() < MIN_KEY_LEN {
            warn!(
                key = CHALLENGE_SECRET_KEY,
                "secret is shorter than {MIN_KEY_LEN} bytes, browser challenge is disabled"
            );
            return None;
        }

        // Terraform always sets these, the defaults are in `variables.tf`.
        Some(Self {
            mac: Hmac::new_from_slice(&key).expect("HMAC accepts keys of any size"),
            max_age: Duration::from_secs(config.get_parsed_or_warn(super::CHALLENGE_MAX_AGE_KEY)?),
            difficulty: config.get_parsed_or_warn(super::CHALLENGE_DIFFICULTY_KEY)?,
        })
    }

    /// Check if the client solved the challenge.
    ///
    /// Panics when the request is not from a client.
    pub(crate) fn check(&self, req: &Request) -> Outcome {
        let client_ip = req
            .get_client_ip_addr()
            .expect("client requests have an IP address");
        let now = SystemTime::now();

        if req
            .get_header_all_str_lossy(COOKIE)
            .into_iter()
            .flat_map(Cookie::split_parse)
            .flatten() // skip malformed cookies
            .filter(|cookie| cookie.name() == COOKIE_NAME)
            .any(|cookie| self.is_solved(cookie.value(), client_ip, now))
        {
            return Outcome::Solved;
        }

        if !can_show_challenge(req) {
            return Outcome::Denied;
        }

        Outcome::Challenged(self.render_page(client_ip, now))
    }

    /// Response with the challenge page.
    fn render_page(&self, client_ip: IpAddr, now: SystemTime) -> Response {
        let html = PAGE
            .replace(
                "{{TOKEN}}",
                &Token::sign(&self.mac, client_ip, now + self.max_age).to_string(),
            )
            .replace("{{DIFFICULTY}}", &self.difficulty.to_string())
            .replace("{{COOKIE}}", COOKIE_NAME)
            .replace("{{MAX_AGE}}", &self.max_age.as_secs().to_string());

        Response::from_status(StatusCode::TOO_MANY_REQUESTS)
            .with_header(CACHE_CONTROL, NO_STORE)
            .with_header(
                CONTENT_SECURITY_POLICY,
                "default-src 'none'; script-src 'unsafe-inline'; \
                 style-src 'unsafe-inline'; frame-ancestors 'none'",
            )
            .with_body_text_html(&html)
    }

    fn is_solved(&self, solution: &str, client_ip: IpAddr, now: SystemTime) -> bool {
        let Ok(solution) = solution.parse::<Solution>() else {
            return false;
        };
        let expires = solution.token().expires();

        now < expires
            // We never sign more than `max_age`. So a shorter `max_age` applies to
            // existing solutions too.
            && expires <= now + self.max_age + CLOCK_SKEW
            && *solution.token() == Token::sign(&self.mac, client_ip, expires)
            && solution.leading_zeros() >= self.difficulty
    }
}

/// Whether the client is opening a page, so it can show the challenge.
///
/// This doesn't have to be safe against fake headers, the request is blocked either way.
fn can_show_challenge(req: &Request) -> bool {
    req.get_method() == Method::GET
        && match req.get_header_str_lossy(SEC_FETCH_MODE) {
            Some(mode) => mode == "navigate",
            // Older browsers don't send `Sec-Fetch-Mode`. We don't accept `*/*`,
            // which is what assets and most API clients send.
            None => req
                .get_header_str_lossy(ACCEPT)
                .is_some_and(|accept| accepts_html(&accept)),
        }
}

/// Whether an `Accept` header explicitly lists `text/html`. Ignores wildcards and `q` values.
fn accepts_html(accept: &str) -> bool {
    accept.split(',').any(|entry| {
        entry
            .split(';')
            .next()
            .map(|media_type| media_type.trim().eq_ignore_ascii_case("text/html"))
            .unwrap_or(false)
    })
}

#[cfg(test)]
mod tests {
    use super::{
        testing::{
            DIFFICULTY, EXPIRES, IP, OTHER_IP, SOLUTION, at, challenge, client_request, page_load,
            solve, valid_cookie,
        },
        *,
    };
    use test_case::test_case;

    // The stores are defined in `fastly.toml`
    #[test_case("test_config", "test_secrets" => true; "valid")]
    #[test_case("test_config", "test_secrets_missing" => false; "missing secret")]
    #[test_case("test_config", "test_secrets_short" => false; "short secret")]
    #[test_case("test_config_missing", "test_secrets" => false; "missing setting")]
    #[test_case("test_config_invalid", "test_secrets" => false; "invalid setting")]
    fn loads(config: &str, secrets: &str) -> bool {
        let config = ConfigStore::open(config);
        let secrets = SecretStore::open(secrets).unwrap();
        Challenge::load(&config, &secrets).is_some()
    }

    #[test]
    fn load_uses_settings() {
        let config = ConfigStore::open("test_config");
        let secrets = SecretStore::open("test_secrets").unwrap();
        let challenge = Challenge::load(&config, &secrets).unwrap();
        assert_eq!(challenge.max_age, Duration::from_secs(3600));
        assert_eq!(challenge.difficulty, 16);
    }

    #[test_case(SOLUTION, IP, EXPIRES - 1 => true; "solution from page")]
    #[test_case(SOLUTION, IP, EXPIRES => false; "expired")]
    #[test_case(SOLUTION, IP, EXPIRES - 3600 - CLOCK_SKEW.as_secs() => true; "longest validity")]
    #[test_case(SOLUTION, IP, EXPIRES - 3600 - CLOCK_SKEW.as_secs() - 1 => false; "valid for too long")]
    #[test_case(SOLUTION, OTHER_IP, EXPIRES - 1 => false; "other ip")]
    #[test_case("", IP, 0 => false; "can't be parsed")]
    fn is_solved(solution: &str, ip: IpAddr, now: u64) -> bool {
        challenge().is_solved(solution, ip, at(now))
    }

    #[test]
    fn rejects_solution_below_difficulty() {
        let mut challenge = challenge();
        challenge.difficulty = SOLUTION.parse::<Solution>().unwrap().leading_zeros() + 1;
        assert!(!challenge.is_solved(SOLUTION, IP, at(EXPIRES - 1)));
    }

    #[test]
    fn rejects_forged_token_with_valid_work() {
        let forged = solve(&format!("{EXPIRES}.{}", "0".repeat(64)));
        assert!(!challenge().is_solved(&forged, IP, at(EXPIRES - 1)));
    }

    #[test]
    fn rejects_huge_expiry() {
        let solution = format!("{}.{}.0", u64::MAX, "0".repeat(64));
        assert!(!challenge().is_solved(&solution, IP, at(EXPIRES)));
    }

    #[test]
    fn rejects_token_without_work() {
        let solution = format!("{}.0", Token::sign(&challenge().mac, IP, at(EXPIRES)));
        assert!(solution.parse::<Solution>().unwrap().leading_zeros() < DIFFICULTY);
        assert!(!challenge().is_solved(&solution, IP, at(EXPIRES - 1)));
    }

    #[test_case("text/html" => true; "only html")]
    #[test_case("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8" => true; "browser")]
    #[test_case("application/json, text/html ; q=0.5" => true; "spaces and parameter")]
    #[test_case("Text/HTML" => true; "upper case")]
    #[test_case("" => false; "empty")]
    #[test_case("*/*" => false; "any type")]
    #[test_case("text/*" => false; "any text")]
    #[test_case("text/html-something" => false; "longer type")]
    #[test_case("application/json;profile=text/html" => false; "in parameter")]
    fn accepts_html(accept: &str) -> bool {
        super::accepts_html(accept)
    }

    // We filter by these values in Datadog
    #[test_case(Outcome::Solved => "solved")]
    #[test_case(Outcome::Challenged(Response::new()) => "challenged")]
    #[test_case(Outcome::Denied => "denied")]
    fn outcome_in_access_log(outcome: Outcome) -> &'static str {
        (&outcome).into()
    }

    // `{}` is replaced with the valid cookie
    #[test_case(&["a=b; {}; c=d=e"]; "one header")]
    #[test_case(&["a=b; flag", "{}"]; "multiple headers")]
    fn check_allows_valid_cookie_among_others(headers: &[&str]) {
        let cookie = valid_cookie();
        let mut req = page_load();
        for header in headers {
            req.append_header(COOKIE, header.replace("{}", &cookie));
        }

        assert!(matches!(challenge().check(&req), Outcome::Solved));
    }

    #[test_case(page_load(); "without cookie")]
    #[test_case(page_load().with_header(COOKIE, format!("{COOKIE_NAME}=1.2.3")); "invalid cookie")]
    #[test_case(page_load().with_header(COOKIE, b"a=\xff".as_slice()); "cookie is not utf8")]
    #[test_case(client_request().with_header(ACCEPT, b"text/html,\xff".as_slice()); "accept is not utf8")]
    #[test_case(client_request().with_header(SEC_FETCH_MODE, "navigate"); "navigation")]
    fn check_challenges_page_loads(req: Request) {
        let Outcome::Challenged(mut resp) = challenge().check(&req) else {
            panic!("wrong outcome");
        };
        assert_eq!(resp.get_status(), StatusCode::TOO_MANY_REQUESTS);
        assert!(resp.take_body_str().contains("<script>"));
    }

    #[test_case(client_request().with_header(ACCEPT, "*/*"); "asset")]
    #[test_case(client_request(); "without accept")]
    #[test_case(page_load().with_header(SEC_FETCH_MODE, "cors"); "fetch for html")]
    #[test_case(page_load().with_method(Method::POST); "post")]
    fn check_denies_everything_else(req: Request) {
        let outcome = challenge().check(&req);
        assert!(matches!(outcome, Outcome::Denied));
        let mut resp = outcome.into_response().unwrap();
        assert_eq!(resp.get_status(), StatusCode::TOO_MANY_REQUESTS);
        assert_eq!(resp.take_body_str(), DENIED_BODY);
    }

    #[test]
    fn render_page() {
        let mut resp = challenge().render_page(IP, at(0));
        assert_eq!(resp.get_status(), StatusCode::TOO_MANY_REQUESTS);
        assert_eq!(
            resp.get_header_str(CACHE_CONTROL),
            Some("private, no-store")
        );
        assert_eq!(resp.get_content_type(), Some(fastly::mime::TEXT_HTML_UTF_8));
        let csp = resp.get_header_str(CONTENT_SECURITY_POLICY).unwrap();
        assert!(csp.starts_with("default-src 'none'; "));

        let html = resp.take_body_str();
        assert!(html.contains(&Token::sign(&challenge().mac, IP, at(3600)).to_string()));
        assert!(html.contains("DIFFICULTY = 16;"));
        assert!(html.contains("MAX_AGE = 3600;"));
        assert!(html.contains(COOKIE_NAME));
        assert!(!html.contains("{{"), "unfilled placeholder");
    }
}
