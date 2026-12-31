use crate::{
    challenge::{Challenge, Outcome},
    config::ConfigStoreExt as _,
    plain_response,
};
use fastly::{
    ConfigStore, Request, Response, SecretStore,
    http::StatusCode,
    security::{self, InspectResponse, InspectVerdict},
};
use tracing::{error, warn};

/// What to do with an inspected request.
pub(crate) enum Decision {
    Allow,
    Block(Response),
    Challenge(Outcome),
}

pub(crate) struct NgWaf {
    corp: String,
    workspace: String,
    /// Rules that block with this status code trigger the browser challenge.
    /// Without it, the challenge is disabled.
    challenge_status: Option<StatusCode>,
    /// `None` when the secret is missing, or the challenge is misconfigured.
    challenge: Option<Challenge>,
}

impl NgWaf {
    pub(crate) fn load(config: &ConfigStore, secrets: &SecretStore) -> Option<Self> {
        let corp = config.get(super::NGWAF_CORP_KEY);
        let workspace = config.get(super::NGWAF_WORKSPACE_KEY);

        let (Some(corp), Some(workspace)) = (corp, workspace) else {
            return None;
        };

        Some(Self {
            corp,
            workspace,
            challenge_status: config.get_parsed(super::CHALLENGE_STATUS_KEY),
            challenge: Challenge::load(config, secrets),
        })
    }

    /// Inspect an incoming request using the signal sciences firewall.
    ///
    /// see
    /// https://www.fastly.com/documentation/solutions/tutorials/next-gen-waf-compute/
    pub(crate) fn inspect(&self, req: &Request) -> Decision {
        let config = security::InspectConfig::from_request(req)
            .corp(&self.corp)
            .workspace(&self.workspace);

        // NOTE: we could later return error status codes for other `InspectVerdict`
        // options, for now we go the safe way, so we don't break anything.

        match security::inspect(config) {
            Ok(inspection) => self.apply(inspection, req),
            Err(err) => {
                error!(error = ?err, "error inspecting request");
                Decision::Allow
            }
        }
    }

    /// Decide what to do with a request, based on the result of the inspection.
    fn apply(&self, inspection: InspectResponse, req: &Request) -> Decision {
        if inspection.is_redirect() {
            // handle NgWAF challenges (like CAPTCHA)
            return Decision::Block(
                inspection
                    .into_redirect()
                    .expect("is_redirect() guarantees a redirect response"),
            );
        }

        match inspection.verdict() {
            InspectVerdict::Block => {
                // `inspection.status()` is the response status code configured
                // in the NgWaf rules.
                // For example, 429 for rate limiting.
                let status = u16::try_from(inspection.status())
                    .ok()
                    .and_then(|status| StatusCode::from_u16(status).ok())
                    .unwrap_or(StatusCode::NOT_ACCEPTABLE);

                if Some(status) != self.challenge_status {
                    // normal blocking rule
                    return Decision::Block(plain_response(status));
                }

                Decision::Challenge(match &self.challenge {
                    Some(challenge) => challenge.check(req),
                    None => {
                        warn!("browser challenge is not configured, denying request");
                        Outcome::Denied
                    }
                })
            }
            InspectVerdict::Allow => Decision::Allow,
            InspectVerdict::Unauthorized => {
                error!("service is not authorized to inspect request");
                Decision::Allow
            }
            InspectVerdict::Other(name) => {
                error!(verdict = name, "unable to inspect request");
                Decision::Allow
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::challenge::testing::{challenge, page_load, valid_cookie};
    use fastly::http::header::{COOKIE, LOCATION};
    use serde_json::json;
    use test_case::test_case;

    const CHALLENGE_STATUS: StatusCode = match StatusCode::from_u16(490) {
        Ok(status) => status,
        Err(_) => panic!("invalid status code"),
    };

    /// Apply an inspection result with `CHALLENGE_STATUS` configured.
    ///
    /// `None` is an invalid status.
    fn apply(verdict: InspectVerdict, status: Option<StatusCode>, req: Request) -> Decision {
        apply_with(
            Some(CHALLENGE_STATUS),
            Some(challenge()),
            verdict,
            status,
            "",
            req,
        )
    }

    fn apply_with(
        challenge_status: Option<StatusCode>,
        challenge: Option<Challenge>,
        verdict: InspectVerdict,
        status: Option<StatusCode>,
        redirect_url: &str,
        req: Request,
    ) -> Decision {
        let ngwaf = NgWaf {
            corp: "corp".into(),
            workspace: "workspace".into(),
            challenge_status,
            challenge,
        };
        // The SDK can only create an `InspectResponse` from JSON.
        let verdict = match verdict {
            InspectVerdict::Allow => "allow".into(),
            InspectVerdict::Block => "block".into(),
            InspectVerdict::Unauthorized => "unauthorized".into(),
            InspectVerdict::Other(name) => name,
        };
        let inspection = serde_json::from_value(json!({
            "response": status.map_or(0, |status| status.as_u16()),
            "redirect_url": redirect_url,
            "tags": [],
            "verdict": verdict,
            "decision_ms": 0,
        }))
        .unwrap();

        ngwaf.apply(inspection, &req)
    }

    fn solved_page_load() -> Request {
        page_load().with_header(COOKIE, valid_cookie())
    }

    #[test_case(InspectVerdict::Allow, Some(StatusCode::OK), page_load(); "allowed")]
    #[test_case(InspectVerdict::Unauthorized, None, page_load(); "inspection not authorized")]
    #[test_case(InspectVerdict::Other("something-new".into()), None, page_load(); "unknown verdict")]
    fn requests_continue(verdict: InspectVerdict, status: Option<StatusCode>, req: Request) {
        assert!(matches!(apply(verdict, status, req), Decision::Allow));
    }

    #[test]
    fn solved_challenge_is_allowed() {
        let decision = apply(
            InspectVerdict::Block,
            Some(CHALLENGE_STATUS),
            solved_page_load(),
        );
        assert!(matches!(decision, Decision::Challenge(Outcome::Solved)));
    }

    #[test]
    fn challenge_status_serves_the_challenge() {
        let decision = apply(InspectVerdict::Block, Some(CHALLENGE_STATUS), page_load());
        assert!(matches!(
            decision,
            Decision::Challenge(Outcome::Challenged(_))
        ));
    }

    #[test]
    fn challenge_status_denies_without_secret() {
        let decision = apply_with(
            Some(CHALLENGE_STATUS),
            None,
            InspectVerdict::Block,
            Some(CHALLENGE_STATUS),
            "",
            solved_page_load(),
        );
        assert!(matches!(decision, Decision::Challenge(Outcome::Denied)));
    }

    /// The response of a block without challenge.
    fn blocked(decision: Decision) -> Response {
        let Decision::Block(resp) = decision else {
            panic!("not blocked");
        };
        resp
    }

    #[test]
    fn challenge_status_stays_blocked_when_not_configured() {
        let mut resp = blocked(apply_with(
            None,
            Some(challenge()),
            InspectVerdict::Block,
            Some(CHALLENGE_STATUS),
            "",
            solved_page_load(),
        ));
        assert_eq!(resp.get_status(), CHALLENGE_STATUS);
        assert_eq!(resp.take_body_str(), "");
    }

    #[test_case(Some(StatusCode::TOO_MANY_REQUESTS) => (StatusCode::TOO_MANY_REQUESTS, "Too Many Requests".into()); "rate limit")]
    #[test_case(Some(StatusCode::NOT_ACCEPTABLE) => (StatusCode::NOT_ACCEPTABLE, "Not Acceptable".into()); "default block")]
    #[test_case(None => (StatusCode::NOT_ACCEPTABLE, "Not Acceptable".into()); "invalid status")]
    fn other_blocks_ignore_a_solved_challenge(status: Option<StatusCode>) -> (StatusCode, String) {
        let mut resp = blocked(apply(InspectVerdict::Block, status, solved_page_load()));
        (resp.get_status(), resp.take_body_str())
    }

    #[test]
    fn redirects_are_passed_on() {
        let url = "https://example.com/";
        let resp = blocked(apply_with(
            Some(CHALLENGE_STATUS),
            None,
            InspectVerdict::Block,
            Some(StatusCode::FOUND),
            url,
            page_load(),
        ));
        assert_eq!(resp.get_status(), StatusCode::FOUND);
        assert_eq!(resp.get_header_str(LOCATION), Some(url));
    }
}
