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
  disallow_search_engines   = true # Set to false when docs.rs is switched over to this deployment.
  # ~40% CPU at 3,300 requests/s in load tests. We might go down to 4 after the
  # migration, if CPU usage with real traffic allows it.
  web_count = 5
  web_config = {
    # Task totals: 8 vCPU, 16 GiB RAM. The app gets 15 GiB, the rest is for Datadog.
    # First load test: ~10 ms CPU per request, so a normal peak hour (1,400/s) needs ~14 cores.
    # Revisit after longer load tests.
    cpu                     = 8192
    memory                  = 16384
    archive_index_cache_gib = 270 # 300 GiB volume minus 30 GiB headroom.
    # Current legacy EBS performance. Cold starts were limited by the Fargate task storage,
    # which only does ~3000 IOPS and ~250 MiB/s.
    prefix_volume = { iops = 8000, throughput = 1000 }
  }
  # Until the switch from the legacy infra, don't run the services that write to the
  # database and storage.
  builder_count             = 0
  watcher_enabled           = false
  consistency_check_enabled = false
  builder_config = {
    # 8 vCPU, 16 GiB RAM. Just enough for per-crate exceptions of 12 GiB; docs.rs checks
    # the available memory before each build.
    instance_type      = "c8i.2xlarge"
    build_memory_limit = "6GiB" # default; per-crate exceptions can raise this.
    # Current legacy EBS performance.
    volume_iops       = 8000
    volume_throughput = 1000
  }
  # Public Datadog embeds, shown on the build queue page.
  build_queue_graph_urls = [
    "https://app.datadoghq.com/graph/embed?token=b103958b5cd3f64c194ba2ebb052e8d38006bcb75a812a33ebd56b9dac8afe1a&height=200&width=400&legend=true",
    "https://app.datadoghq.com/graph/embed?token=cb20cc3307f0a851a8db0d1ab42268569f46285070a961ed2d59cc3aa1b21c1d&height=200&width=400&legend=true",
  ]
  db_instance_class = "db.r8g.xlarge" # 4 vCPUs. 32 GiB RAM, fits the whole database. max_connections < ~3600 (RDS default: RAM/9531392).
  db_storage        = { allocated = 100, max_allocated = 200 }
  db_parameters = {
    max_wal_size               = "8192"  # MB, like legacy
    work_mem                   = "16384" # kB, to reduce the temporary files seen on legacy
    log_min_duration_statement = "1000"  # ms
    log_lock_waits             = "1"
  }
  db_pool = {
    # Per task. A cold start at ~2.8k requests/s used all 150 in its first minute; RDS stays
    # below its ~3600, also with the extra web task during deployments:
    # 6 web x 200 + watcher 10 + 6 builders x 4 + admin 10 = 1244.
    web     = { min_idle = 20, max_size = 200 }
    watcher = { min_idle = 1, max_size = 10 }
    builder = { min_idle = 1, max_size = 4 }
  }

  # One-time ~10TB migration from the legacy bucket managed in terraform/docs-rs.
  s3_migration_enabled            = true
  s3_migration_source_bucket_name = "rust-docs-rs"

  # Event-driven replication from legacy docs.rs bucket.
  s3_crr_enabled = true
}
