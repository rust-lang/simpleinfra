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
  github_environment        = "production"
  datadog_environment       = "prod" # "production" is used by the legacy Fastly service
  sentry_environment        = "prod" # "production" is used by the legacy infra
  sentry_traces_sample_rate = 0.001
  domain                    = "docs-rs-prod.rust-lang.net"
  bastion_security_group_id = dependency.vpc.outputs.bastion_security_group_id
  web_count                 = 2
  # Until the switch from the legacy infra, don't run the services that write to the
  # database and storage.
  builder_count             = 0
  watcher_enabled           = false
  consistency_check_enabled = false
  builder_config = {
    # 16 vCPU, 32 GiB RAM: headroom for 12-vCPU builds and 12 GiB memory exceptions.
    instance_type      = "c8i.4xlarge"
    build_cpu_limit    = 12
    build_memory_limit = "6GiB" # default; per-crate exceptions can raise this.
    # Current legacy EBS performance.
    volume_iops       = 8000
    volume_throughput = 1000
  }
  db_instance_class = "db.m6i.large" # 2 vCPUs. 8 GiB RAM. max_connections < ~900 (RDS default: RAM/9531392).
  db_pool = {
    web     = { min_idle = 1, max_size = 10 }
    watcher = { min_idle = 1, max_size = 10 }
    builder = { min_idle = 1, max_size = 4 }
  }

  # One-time ~10TB migration from the legacy bucket managed in terraform/docs-rs.
  s3_migration_enabled            = true
  s3_migration_source_bucket_name = "rust-docs-rs"

  # Event-driven replication from legacy docs.rs bucket.
  s3_crr_enabled = true
}
