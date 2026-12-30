# Shared by the ecs-cluster (ALB idle timeout), docs-rs (app timeout) and docs-rs-fastly (first byte timeout) units.
locals {
  request_timeout_s = 120
}
