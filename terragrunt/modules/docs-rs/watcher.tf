module "watcher" {
  source = "../ecs-task"

  name           = "docs-rs-registry-watcher"
  container_name = "app"
  cpu            = 1024
  memory         = 5120
  port_mappings  = []

  command = ["start"]

  datadog = merge(local.datadog, { apm = { sampling_percentage = 10, rare_sampler = true } })

  environment_variables = merge(local.common_environment, {
    DOCSRS_MIN_POOL_IDLE                  = var.db_pool.watcher.min_idle
    DOCSRS_MAX_POOL_SIZE                  = var.db_pool.watcher.max_size
    DOCSRS_DELAY_BETWEEN_REGISTRY_FETCHES = "30s"
    DOCSRS_ONLY_EXISTING_CRATES           = var.watcher_config.only_existing_crates
    DOCSRS_MAX_QUEUED_REBUILDS            = var.watcher_config.max_queued_rebuilds
    DOCSRS_MAX_QUEUED_OLD_REBUILDS        = var.watcher_config.max_queued_old_rebuilds
    DOCSRS_STATISTICS_STATEMENT_TIMEOUT   = "30s"
  })
  computed_secrets = merge(local.common_computed_secrets, {
    DOCSRS_GITHUB_ACCESSTOKEN = local.github_token_arn
  })
}

resource "aws_security_group" "watcher" {
  name        = "docs-rs-registry-watcher"
  description = "Outbound access for the docs.rs registry watcher; no inbound access"
  vpc_id      = var.cluster_config.vpc_id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# Unlike the web service, this background service needs no load balancer.
resource "aws_ecs_service" "watcher" {
  name             = "docs-rs-registry-watcher"
  cluster          = var.cluster_config.cluster_id
  task_definition  = module.watcher.task_arn
  desired_count    = 1
  launch_type      = "FARGATE"
  platform_version = "1.4.0"

  # Stop the existing watcher before starting its replacement. The default
  # rolling deployment configuration would briefly run two watchers.
  deployment_minimum_healthy_percent = 0
  deployment_maximum_percent         = 100

  enable_ecs_managed_tags = true

  network_configuration {
    subnets         = var.cluster_config.subnet_ids
    security_groups = [aws_security_group.watcher.id]
    # These subnets currently require public IPs for outbound AWS/API access.
    assign_public_ip = true
  }
}

# Registry removals and `database synchronize` list and delete stored objects.
# Cover the whole storage bucket so this policy need not track storage layouts.
resource "aws_iam_role_policy" "watcher" {
  name = "storage"
  role = module.watcher.task_execution_role_id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = aws_s3_bucket.storage.arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:DeleteObject"]
        Resource = "${aws_s3_bucket.storage.arn}/*"
      },
    ]
  })
}
