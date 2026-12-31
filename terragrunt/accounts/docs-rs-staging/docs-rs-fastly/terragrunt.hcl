locals {
  web = read_terragrunt_config("../web.hcl").locals
}

terraform {
  # Copy the whole repo: the WASM crate depends on crates/fastly-access-log.
  source = "${get_repo_root()}//terragrunt/modules/docs-rs-fastly"
}

include "root" {
  path = find_in_parent_folders("root.hcl")
}

dependency "dns_zone" {
  config_path = "../dns-zone"
}

dependency "cluster" {
  config_path = "../ecs-cluster"
}

# Ordering only: the docs-rs listener rule that routes the origin host to
# docs-rs-web has no output to depend on.
dependencies {
  paths = ["../docs-rs"]
}

inputs = {
  domain  = dependency.dns_zone.outputs.name
  zone_id = dependency.dns_zone.outputs.id
  # ALB of the ECS cluster; its HTTPS listener routes this host to docs-rs-web.
  origin = {
    domain  = dependency.cluster.outputs.config.lb_domain
    use_ssl = true
  }
  # Shielding stays off until the `origin-auth` secret is set in the Fastly UI:
  # with a shield POP configured, the service fails every request while the
  # secret is missing. Then enable it with Ashburn, closest to the us-east-1 ALB:
  # shield_pop = "iad-va-us"
  first_byte_timeout_s      = local.web.request_timeout_s + 10
  hsts_max_age              = 300
  crate_subdomains          = true # with `apex_domain` in ../docs-rs
  block_crawlers            = local.web.disallow_search_engines
  datadog_env               = "staging"
  datadog_api_key_parameter = "/docs-rs/datadog-api-key"
  store_name_prefix         = "docs_rs_staging"
}
