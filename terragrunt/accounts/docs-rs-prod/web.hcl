locals {
  # Shared by the ecs-cluster (ALB idle timeout) and docs-rs (app timeout) units.
  request_timeout_s = 120
  # For the docs-rs unit (robots.txt, `noindex`), and `block_crawlers` once there is a docs-rs-fastly unit.
  # FIXME:  Set to false when docs.rs is switched over to this deployment.
  disallow_search_engines = true
}
