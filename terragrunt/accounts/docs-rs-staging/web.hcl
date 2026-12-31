locals {
  # Shared by the ecs-cluster (ALB idle timeout), docs-rs (app timeout) and docs-rs-fastly (first byte timeout) units.
  request_timeout_s = 120
  # Shared by the docs-rs (robots.txt, `noindex`) and docs-rs-fastly (WAF rule) units.
  disallow_search_engines = true
}
