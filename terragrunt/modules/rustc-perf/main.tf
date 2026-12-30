// The ECR repository is used by CI to store the container image, which will
// then be fetched by the ECS service.
module "ecr" {
  source = "../ecr-repo"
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
  role       = aws_iam_role.task_execution.name
  policy_arn = aws_iam_policy.read_database_url.arn
}

// The service runs on the ECS cluster defined in `terraform/shared`.
locals {
  cluster_config = data.terraform_remote_state.shared.outputs.ecs_cluster_config
}

// A CloudWatch log group called "/ecs/rustc-perf" is created along with the
// task, and the task has the required permissions to push logs to it, as well
// as creating log streams inside it.
resource "aws_cloudwatch_log_group" "task" {
  name              = "/ecs/rustc-perf"
  retention_in_days = 7
}

resource "aws_ecs_task_definition" "task" {
  family       = "rustc-perf"
  cpu          = 1024
  memory       = 2048
  network_mode = "awsvpc"

  execution_role_arn       = aws_iam_role.task_execution.arn
  requires_compatibilities = ["FARGATE"]

  container_definitions = <<EOF
[
  {
    "name": "app",
    "image": "${module.ecr.url}",
    "essential": true,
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
    "environment": [
      {
        "name": "RUST_LOG",
        "value": "site=debug,database=trace"
      },
      {
        "name": "PORT",
        "value": "80"
      },
      {
        "name": "RUSTC_PERF_REPOSITORY",
        "value": "rust-lang/rust"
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
  }
]
EOF
}

resource "aws_ecs_service" "service" {
  name             = "rustc-perf"
  cluster          = local.cluster_config.cluster_id
  task_definition  = aws_ecs_task_definition.task.arn
  desired_count    = 1
  launch_type      = "FARGATE"
  platform_version = "1.4.0"

  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200

  enable_ecs_managed_tags = true

  load_balancer {
    target_group_arn = aws_lb_target_group.service.arn
    container_name   = "app"
    container_port   = 80
  }

  network_configuration {
    subnets          = local.cluster_config.subnet_ids
    security_groups  = [local.cluster_config.service_security_group_id]
    assign_public_ip = false
  }
}
