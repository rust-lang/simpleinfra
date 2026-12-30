locals {
  web = read_terragrunt_config("../web-timeout.hcl").locals
}

include "root" {
  path = find_in_parent_folders("root.hcl")
}

dependency "dns_zone" {
  config_path = "../dns-zone"
}

dependency "vpc" {
  config_path = "../vpc"
}

inputs = {
  idle_timeout_s       = local.web.request_timeout_s + 10
  cluster_name         = "docs-rs-staging"
  load_balancer_domain = "ecs.${dependency.dns_zone.outputs.name}"
  zone_id              = dependency.dns_zone.outputs.id
  vpc_id               = dependency.vpc.outputs.id
  subnet_ids           = dependency.vpc.outputs.public_subnets
  # Only reached through Fastly (docs-rs-fastly); blocks direct access.
  restrict_ingress_to_fastly = true
}
