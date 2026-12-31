variable "name" {
  type = string
}

variable "command" {
  type        = list(string)
  default     = null
  description = "Override the image's default command; null keeps the image default."
}

variable "repo" {
  type = string
}

variable "github_environment" {
  type        = string
  description = "GitHub environment used by GitHub Actions OIDC to upload the Docker image to ECR."
}

variable "gh_oidc_arn" {
  type        = string
  description = "ARN of a GitHub Actions OIDC provider to use when creating the CI role."
  default     = null
}

variable "platform_version" {
  type = string
}

variable "cpu" {
  description = "Total CPU units for the task, including any Datadog sidecars."
  type        = number
}

variable "memory" {
  description = "Total memory in MiB for the task, including any Datadog sidecars."
  type        = number
}

variable "tasks_count" {
  type = number
}

variable "ephemeral_storage_gb" {
  type    = number
  default = 21
}

variable "ebs_volume" {
  type = object({
    name       = optional(string, "ebs")
    mount_path = string
    size_gib   = number
    iops       = number
    throughput = number
  })
  default     = null
  description = "gp3 volume (throughput in MiB/s) mounted in the application container. Every task gets a new, empty one, deleted when the task stops."
}

variable "expose_http" {
  type = object({
    container_port = number
    prometheus     = string
    domains        = list(string)
    zone_id        = string

    health_check_path     = string
    health_check_interval = number
    health_check_timeout  = number

    health_check_grace_period_seconds = optional(number, 0)
  })
}

variable "environment" {
  type    = map(string)
  default = {}
}

variable "secrets" {
  type    = map(string)
  default = {}
  validation {
    condition     = !contains([for key, value in var.secrets : value if substr(value, 0, 4) != "arn:"], false)
    error_message = "Computed secrets must not be ARNs."
  }
}

variable "computed_secrets" {
  type    = map(string)
  default = {}
  validation {
    condition     = !contains([for key, value in var.computed_secrets : value if substr(value, 0, 4) == "arn:"], false)
    error_message = "Computed secrets must be ARNs."
  }
}

variable "additional_security_group_ids" {
  type        = list(string)
  default     = []
  description = "List of additional security groups to add to the service"
}

variable "cluster_config" {
  type = object({
    cluster_id                = string,
    lb_listener_arn           = string,
    service_security_group_id = string,
    subnet_ids                = list(string),
    vpc_id                    = string,
  })
}

variable "datadog" {
  description = "Optional Fargate Agent (task metrics and OTLP/gRPC) and FireLens logging. The API key must be an SSM parameter; use the AWS-managed SSM key or separately grant kms:Decrypt. Sidecar resources are reserved from the total task CPU and memory."
  type = object({
    api_key_parameter_arn = string
    environment           = string
    # Enables APM for OTLP traces. Error traces are kept regardless of sampling.
    apm = optional(object({
      sampling_percentage = number
      rare_sampler        = optional(bool, false)
    }))
  })
  default = null

  validation {
    condition = var.datadog == null ? true : (
      can(regex("^arn:[^:]+:ssm:[^:]+:[0-9]{12}:parameter/.+", var.datadog.api_key_parameter_arn)) &&
      length(trimspace(var.datadog.environment)) > 0 &&
      (var.datadog.apm == null ? true : var.datadog.apm.sampling_percentage > 0 && var.datadog.apm.sampling_percentage <= 100)
    )
    error_message = "Datadog requires an SSM parameter ARN, a nonempty environment, and an APM sampling percentage in (0, 100]."
  }
}

variable "deregistration_delay_s" {
  type        = number
  default     = 30
  description = "How long the ALB lets in-flight requests finish on a deregistering task"
}

variable "load_balancing_algorithm" {
  type        = string
  default     = "round_robin"
  description = "How the ALB distributes requests: round_robin, least_outstanding_requests or weighted_random"
}

variable "deployment_maximum_percent" {
  type        = number
  default     = 200
  description = "Upper limit of running tasks during a deployment, as a percentage of tasks_count"
}
