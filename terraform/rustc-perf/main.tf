// The ECR repository is used by CI to store the container image, which will
// then be fetched by the ECS service.
module "ecr" {
  source = "../shared/modules/ecr-repo"
  name   = "rust-rustc-perf"
}

data "aws_ssm_parameter" "rustc_perf" {
  for_each = toset([
    "github-token",
    "webhook-secret",
    "collector-secret",
  ])
  name = "/prod/ecs/rustc-perf/${each.value}"
}

data "aws_ssm_parameter" "database_url" {
  name = "/prod/rds/shared/connection-urls/rustc_perf"
}

resource "aws_iam_policy" "read_database_url" {
  name = "ecs--rustc-perf"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "AllowReadingConnectionUrl"
        Effect   = "Allow"
        Action   = "ssm:GetParameters"
        Resource = data.aws_ssm_parameter.database_url.arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "read_database_url" {
  role       = module.ecs_task.execution_role_name
  policy_arn = aws_iam_policy.read_database_url.arn
}

// Create before applying: a SecureString with the default aws/ssm KMS key,
// holding a Datadog API key dedicated to rustc-perf (revocable without breaking
// other hosts). The execution role can already read /prod/ecs/rustc-perf/* but
// lacks kms:Decrypt for a customer-managed key (tasks wouldn't start). A String
// would put the key in state; with_decryption = false keeps it encrypted.
data "aws_ssm_parameter" "datadog_api_key" {
  name            = "/prod/ecs/rustc-perf/datadog-api-key"
  with_decryption = false
}

locals {
  // Value of the app's com.datadoghq.ad.checks docker label.
  datadog_openmetrics_check = jsonencode({
    openmetrics = {
      instances = [{
        openmetrics_endpoint = "http://localhost:80/perf/metrics"
        namespace            = "rustc_perf"
        raw_metric_prefix    = "rustc_perf_"
        metrics              = [".*"]
      }]
    }
  })
}


module "ecs_task" {
  source = "../shared/modules/ecs-task"

  name   = "rustc-perf"
  cpu    = 1024
  memory = 3072 // Includes the Agent's 512 MiB cap; the app has no limit and gets the rest.

  log_retention_days = 7
  ecr_repositories_arns = [
    module.ecr.arn,
  ]

  // The Datadog Agent sidecar scrapes the app's Prometheus endpoint with the
  // OpenMetrics check, configured by the app's Autodiscovery docker label. The
  // containers share the task's network namespace, so localhost reaches the app.
  // The Agent is not essential: once running, its exit doesn't stop the app, but
  // the task can't start if the Agent's image or API key can't be fetched. The
  // CPU shares give the app priority over the Agent when the CPU is contended.
  containers = <<EOF
[
  {
    "name": "app",
    "image": "${module.ecr.url}",
    "essential": true,
    "cpu": 896,
    "portMappings": [
      {
        "containerPort": 80,
        "hostPort": 80
      }
    ],
    "logConfiguration": {
      "logDriver": "awslogs",
      "options": {
        "awslogs-group": "/ecs/rustc-perf",
        "awslogs-region": "us-west-1",
        "awslogs-stream-prefix": "rustc-perf"
      }
    },
    "dockerLabels": {
      "com.datadoghq.tags.env": "prod",
      "com.datadoghq.tags.service": "rustc-perf",
      "com.datadoghq.ad.checks": ${jsonencode(local.datadog_openmetrics_check)}
    },
    "environment": [
      {
        "name": "RUST_LOG",
        "value": "site=debug,database=trace"
      },
      {
        "name": "PORT",
        "value": "80"
      }
    ],
    "secrets": [
      {
        "name": "GITHUB_API_TOKEN",
        "valueFrom": "${data.aws_ssm_parameter.rustc_perf["github-token"].arn}"
      },
      {
        "name": "GITHUB_WEBHOOK_SECRET",
        "valueFrom": "${data.aws_ssm_parameter.rustc_perf["webhook-secret"].arn}"
      },
      {
        "name": "COLLECTOR_SECRET",
        "valueFrom": "${data.aws_ssm_parameter.rustc_perf["collector-secret"].arn}"
      },
      {
        "name": "DATABASE_URL",
        "valueFrom": "${data.aws_ssm_parameter.database_url.arn}"
      }
    ]
  },
  {
    "name": "datadog-agent",
    "image": "public.ecr.aws/datadog/agent:7",
    "essential": false,
    "cpu": 128,
    "memory": 512,
    "restartPolicy": {
      "enabled": true
    },
    "logConfiguration": {
      "logDriver": "awslogs",
      "options": {
        "awslogs-group": "/ecs/rustc-perf",
        "awslogs-region": "us-west-1",
        "awslogs-stream-prefix": "datadog-agent"
      }
    },
    "environment": [
      {
        "name": "ECS_FARGATE",
        "value": "true"
      },
      {
        "name": "DD_SITE",
        "value": "datadoghq.com"
      },
      {
        "name": "DD_ENV",
        "value": "prod"
      },
      {
        "name": "DD_TAGS",
        "value": "env:prod"
      },
      {
        "name": "DD_APM_ENABLED",
        "value": "false"
      },
      {
        "name": "DD_LOGS_ENABLED",
        "value": "false"
      },
      {
        "name": "DD_PROCESS_AGENT_ENABLED",
        "value": "false"
      }
    ],
    "secrets": [
      {
        "name": "DD_API_KEY",
        "valueFrom": "${data.aws_ssm_parameter.datadog_api_key.arn}"
      }
    ]
  }
]
EOF
}

module "ecs_service" {
  source           = "../shared/modules/ecs-service"
  cluster_config   = data.terraform_remote_state.shared.outputs.ecs_cluster_config
  platform_version = "1.4.0"

  name        = "rustc-perf"
  task_arn    = module.ecs_task.arn
  tasks_count = 1

  http_container = "app"
  http_port      = 80

  domains = ["perf.rust-lang.org"]
}
