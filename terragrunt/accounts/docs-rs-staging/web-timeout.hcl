# Shared by the ecs-cluster (ALB idle timeout) and docs-rs (app timeout) units.
locals {
  request_timeout_s = 120
}
