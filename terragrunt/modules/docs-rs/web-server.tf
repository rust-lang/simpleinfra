resource "aws_security_group" "web" {
  vpc_id = var.cluster_config.vpc_id
  name   = "docs-rs-web"
}

module "web" {
  source         = "../ecs-app"
  cluster_config = var.cluster_config

  github_environment = var.github_environment
  gh_oidc_arn        = module.gh_oidc.arn
  name               = "docs-rs-web"
  repo               = "rust-lang/docs.rs"

  cpu              = var.web_config.cpu
  memory           = var.web_config.memory
  datadog          = merge(local.datadog, { apm = { sampling_percentage = 1, rare_sampler = true } })
  tasks_count      = var.web_count
  platform_version = "1.4.0"

  # For the image; DOCSRS_PREFIX has its own volume.
  ephemeral_storage_gb = 30

  ebs_volume = {
    mount_path = local.common_environment.DOCSRS_PREFIX
    # Headroom for running downloads, temporary files and file system overhead.
    size_gib   = var.web_config.archive_index_cache_gib + 30
    iops       = var.web_config.prefix_volume.iops
    throughput = var.web_config.prefix_volume.throughput
  }

  # The image defaults to port 3000; the ECS service and ALB target port 80.
  command = ["0.0.0.0:80"]

  environment = merge(local.common_environment, {
    DOCSRS_ARCHIVE_INDEX_CACHE_EVICTION_POLICY = "lru"
    DOCSRS_ARCHIVE_INDEX_THREADS               = "128"

    DOCSRS_ARCHIVE_INDEX_CACHE_MAX_SIZE = "${var.web_config.archive_index_cache_gib}GiB"

    DOCSRS_REQUEST_TIMEOUT               = "${var.request_timeout_s}s"
    DOCSRS_REPORT_REQUEST_TIMEOUTS       = "true"
    CACHE_CONTROL_STALE_WHILE_REVALIDATE = "1d"

    DOCSRS_DISALLOW_SEARCH_ENGINES = tostring(var.disallow_search_engines)

    # No CDN invalidation worker is configured for this web deployment.
    DOCSRS_CACHE_INVALIDATEABLE_RESPONSES = "false"

    DOCSRS_BUILD_QUEUE_GRAPH_URLS = join(" ", var.build_queue_graph_urls)

    # One render thread per full vCPU.
    DOCSRS_RENDER_THREADS = tostring(max(1, floor(var.web_config.cpu / 1024)))
    DOCSRS_MIN_POOL_IDLE  = tostring(var.db_pool.web.min_idle)
    DOCSRS_MAX_POOL_SIZE  = tostring(var.db_pool.web.max_size)

    DOCSRS_MAX_CONNECTION_LIFETIME = "24h"
    }, var.apex_domain == null ? {} : {
    # Enables crate subdomains (`<crate>.<apex>`); absolute links are built from it.
    DOCSRS_APEX_URL = "https://${var.apex_domain}"
  })

  computed_secrets = merge(local.common_computed_secrets, {
    DOCSRS_CRATESIO_TOKEN = data.aws_ssm_parameter.cratesio_token.arn
  })

  # ECS always waits this long before stopping an old task, even without open
  # requests, and only then starts the next new one. So this also spaces out the
  # cold tasks: in load tests, a new task needed 2-4 minutes until its archive
  # index cache was warm enough. With 60s, the next one starts after ~3.5 minutes.
  # Requests still running after that are cut off, but old tasks are warm and
  # answer within a few seconds.
  deregistration_delay_s = 60

  # New tasks are slow until their archive index cache is warm. Send them fewer
  # requests while others respond faster.
  load_balancing_algorithm = "least_outstanding_requests"

  # Replace tasks one by one: new tasks have a cold archive index cache, and
  # starting all of them at once overloads the database and S3. ECS rounds down,
  # so this allows exactly one extra task.
  deployment_maximum_percent = 100 + ceil(100 / max(1, var.web_count))

  expose_http = {
    container_port = 80
    prometheus     = null
    domains        = [var.cluster_config.lb_domain, var.domain]
    zone_id        = var.zone_id

    health_check_path     = "/-/health"
    health_check_interval = 5
    health_check_timeout  = 2

    # Startup fills the DB pool to DOCSRS_MIN_POOL_IDLE before serving.
    health_check_grace_period_seconds = 60
  }

  # Allow database access
  additional_security_group_ids = [aws_security_group.web.id]
}

resource "aws_iam_role_policy" "web" {
  role = module.web.role_id
  name = "inline"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetObjectTagging",
          "s3:GetObject",
          "s3:ListBucket",
        ]
        Resource = [
          aws_s3_bucket.storage.arn,
          "${aws_s3_bucket.storage.arn}/*",
        ]
      }
    ]
  })
}
