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

dependency "cluster" {
  config_path = "../ecs-cluster"
}

inputs = {
  request_timeout_s         = local.web.request_timeout_s
  zone_id                   = dependency.dns_zone.outputs.id
  cluster_config            = dependency.cluster.outputs.config
  private_subnet_ids        = dependency.vpc.outputs.private_subnets
  github_environment        = "staging"
  datadog_environment       = "staging"
  sentry_environment        = "staging"
  sentry_traces_sample_rate = 0.001
  domain                    = "docs-rs-staging.rust-lang.net"
  apex_domain               = "docs-rs-staging.rust-lang.net"
  bastion_security_group_id = dependency.vpc.outputs.bastion_security_group_id
  builder_image_version     = "latest" # Prefer a published SHA tag or digest for repeatable rollouts.
  disallow_search_engines   = true
  web_count                 = 2
  web_config = {
    # Task totals: 1 vCPU, 2 GiB RAM. The app gets 1 GiB, the rest is for Datadog.
    cpu                     = 1024
    memory                  = 2048
    archive_index_cache_gib = 10
    prefix_volume           = { iops = 3000, throughput = 125 } # gp3 baseline, no extra cost.
  }
  builder_count = 2
  builder_config = {
    # Each host: 4 vCPU, 8 GiB RAM. About 6 GiB are free for builds, so stay well below that.
    instance_type      = "c8i.xlarge"
    build_memory_limit = "4GiB"
  }
  # Public Datadog embeds, shown on the build queue page.
  build_queue_graph_urls = [
    "https://app.datadoghq.com/graph/embed?token=5f4c9f31345a5281371b2082c37f462a8fe442ba05992773614b728b500adedb&height=200&width=400&legend=true",
    "https://app.datadoghq.com/graph/embed?token=73a2e8ec4ab93e1b6381b0c6b55b3e8ea7822488c5f7e36346cf80ed9ac6b29b&height=200&width=400&legend=true",
  ]
  db_instance_class = "db.t4g.small" # 2 vCPUs. 2 GiB RAM. max_connections < ~225 (RDS default: RAM/9531392).
  db_storage        = { allocated = 20, max_allocated = 100 }
  db_parameters = {
    log_min_duration_statement = "1000" # ms
    log_lock_waits             = "1"
  }
  db_pool = {
    web     = { min_idle = 1, max_size = 10 }
    watcher = { min_idle = 1, max_size = 10 }
    builder = { min_idle = 1, max_size = 4 }
  }
}
