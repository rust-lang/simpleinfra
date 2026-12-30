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

  # Total task resources, including Datadog; leave 1 GiB for the app.
  cpu                  = 1024
  memory               = 2048
  datadog              = merge(local.datadog, { apm = { sampling_percentage = 1, rare_sampler = true } })
  tasks_count          = var.web_count
  platform_version     = "1.4.0"
  ephemeral_storage_gb = 40

  # The image defaults to port 3000; the ECS service and ALB target port 80.
  command = ["0.0.0.0:80"]

  environment = merge(local.common_environment, {
    DOCSRS_ARCHIVE_INDEX_CACHE_EVICTION_POLICY = "lru"

    # Leave space for the image and other files on the 40 GiB task disk.
    DOCSRS_ARCHIVE_INDEX_CACHE_MAX_SIZE = "10GiB"

    DOCSRS_REQUEST_TIMEOUT               = "${var.request_timeout_s}s"
    DOCSRS_REPORT_REQUEST_TIMEOUTS       = "true"
    CACHE_CONTROL_STALE_WHILE_REVALIDATE = "1d"

    DOCSRS_DISALLOW_SEARCH_ENGINES = tostring(var.disallow_search_engines)

    # No CDN invalidation worker is configured for this web deployment.
    DOCSRS_CACHE_INVALIDATEABLE_RESPONSES = "false"

    DOCSRS_BUILD_QUEUE_GRAPH_URLS = join(" ", var.build_queue_graph_urls)

    # Size concurrency for the 0.25 vCPU web task, rather than the legacy daemon.
    DOCSRS_RENDER_THREADS = "1"
    DOCSRS_MIN_POOL_IDLE  = tostring(var.db_pool.web.min_idle)
    DOCSRS_MAX_POOL_SIZE  = tostring(var.db_pool.web.max_size)
    }, var.apex_domain == null ? {} : {
    # Enables crate subdomains (`<crate>.<apex>`); absolute links are built from it.
    DOCSRS_APEX_URL = "https://${var.apex_domain}"
  })

  computed_secrets = merge(local.common_computed_secrets, {
    DOCSRS_CRATESIO_TOKEN = data.aws_ssm_parameter.cratesio_token.arn
  })

  # Let in-flight requests run to their timeout while a task drains.
  deregistration_delay_s = var.request_timeout_s + 10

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
