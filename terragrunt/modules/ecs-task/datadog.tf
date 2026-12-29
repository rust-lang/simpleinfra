locals {
  datadog_container_cpu     = 128
  datadog_agent_memory      = 768
  datadog_log_router_memory = 256

  cloudwatch_logging = {
    logDriver = "awslogs"
    options = {
      "awslogs-group"         = aws_cloudwatch_log_group.task.name
      "awslogs-region"        = data.aws_region.current.id
      "awslogs-stream-prefix" = var.container_name
    }
  }

  datadog_app_environment = var.datadog == null ? {} : {
    OTEL_EXPORTER_OTLP_ENDPOINT = "http://localhost:4317"
    OTEL_SERVICE_NAME           = var.name
    OTEL_RESOURCE_ATTRIBUTES = join(",", compact([
      lookup(var.environment_variables, "OTEL_RESOURCE_ATTRIBUTES", ""),
      "deployment.environment.name=${var.datadog.environment}",
    ]))
  }

  datadog_app_settings = merge([for config in var.datadog[*] : {
    cpu    = var.cpu - 2 * local.datadog_container_cpu
    memory = var.memory - local.datadog_agent_memory - local.datadog_log_router_memory
    # ECS stops containers in reverse order: keep the Agent up for the final
    # OTLP flush. START, not HEALTHY, so a broken Agent can't block the app.
    dependsOn = [{ containerName = "datadog-agent", condition = "START" }]
  }]...)
}

module "datadog_ecs_fargate_task" {
  source  = "DataDog/ecs-datadog/aws//modules/ecs_fargate"
  version = "1.2.2"
  count   = var.datadog == null ? 0 : 1

  family                   = var.name
  cpu                      = var.cpu
  memory                   = var.memory
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  ephemeral_storage        = { size_in_gib = var.ephemeral_storage_gb }
  container_definitions    = jsonencode([local.app_container])
  volumes                  = [for v in var.ebs_volume[*] : { name = v.name, configure_at_launch = true }]
  pid_mode                 = null

  # Keep application permissions and SSM access in this wrapper. Upstream's
  # automatic secret policy grants Secrets Manager access, not SSM access.
  task_role = {
    arn                    = aws_iam_role.task.arn
    add_dd_ecs_permissions = false
  }
  execution_role = {
    arn                    = aws_iam_role.task_execution.arn
    add_dd_ecs_permissions = false
  }
  dd_api_key_secret = { arn = var.datadog.api_key_parameter_arn }
  dd_env            = var.datadog.environment
  dd_service        = var.name
  dd_tags           = "env:${var.datadog.environment}"

  dd_cpu              = local.datadog_container_cpu
  dd_memory_limit_mib = local.datadog_agent_memory
  # Agent health/API key failures must not stop the app or block its startup.
  dd_essential                     = false
  dd_is_datadog_dependency_enabled = false

  # Allow the Agent's local health command (20s internal timeout) to finish
  # under CPU contention instead of having ECS kill the probe after 5s.
  dd_health_check = {
    command      = ["CMD-SHELL", "/probe.sh"]
    interval     = 15
    retries      = 3
    start_period = 60
    timeout      = 30
  }

  # Use the Agent's OTLP receiver for our existing Rust metrics exporter.
  # No DogStatsD/APM socket mounts or process namespace sharing are needed.
  dd_dogstatsd = { enabled = false, socket_enabled = false }
  dd_apm       = { enabled = var.datadog.apm != null, socket_enabled = false }
  dd_environment = [for name, value in merge({
    DD_ENV                                          = var.datadog.environment
    DD_SERVICE                                      = var.name
    DD_OTLP_CONFIG_RECEIVER_PROTOCOLS_GRPC_ENDPOINT = "0.0.0.0:4317"
    DD_APM_ENABLED                                  = tostring(var.datadog.apm != null)
    DD_LOGS_ENABLED                                 = "false"
    DD_PROCESS_AGENT_ENABLED                        = "false"
    HOST_PROC                                       = "/proc"
    }, var.datadog.apm == null ? {} : {
    DD_OTLP_CONFIG_TRACES_PROBABILISTIC_SAMPLER_SAMPLING_PERCENTAGE = tostring(var.datadog.apm.sampling_percentage)
    DD_APM_ENABLE_RARE_SAMPLER                                      = tostring(var.datadog.apm.rare_sampler)
    # The error sampler keeps error traces dropped by the percentage sampler.
    # 0 would disable it and drop those errors; a high cap keeps all of them.
    DD_APM_ERROR_TPS = "1000"
  }) : { name = name, value = value }]

  dd_log_collection = {
    enabled = true
    fluentbit_config = {
      # https://github.com/aws/aws-for-fluent-bit#aws-distro-for-fluent-bit-release-tags
      image_version = "stable"
      cpu           = local.datadog_container_cpu
      # Upstream emits this as memory_limit_mib, not ECS's memory field.
      # Treat it as a budget; only the task/app/Agent hard limits are enforced.
      memory_limit_mib                 = local.datadog_log_router_memory
      is_log_router_essential          = true
      is_log_router_dependency_enabled = true
      firelens_options = {
        config_file_type  = "file"
        config_file_value = "/fluent-bit/configs/parse-json.conf"
      }
      log_driver_configuration = {
        host_endpoint = "http-intake.logs.datadoghq.com"
        tls           = true
        compress      = "gzip"
        service_name  = var.name
        source_name   = "ecs"
        message_key   = "log"
      }
    }
  }
}
