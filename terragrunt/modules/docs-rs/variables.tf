variable "zone_id" {
  type        = string
  description = "The DNS zone where the DNS records should live"
}

variable "domain" {
  type        = string
  description = "The domain of the docs.rs instance"
}

variable "private_subnet_ids" {
  type        = list(string)
  description = "Private subnet ids"
}

variable "bastion_security_group_id" {
  type        = string
  description = "Bastion security group allowed to connect to the database."
}

variable "cluster_config" {
  type = object({
    cluster_id                = string,
    lb_listener_arn           = string,
    lb_domain                 = string
    lb_idle_timeout_s         = number
    service_security_group_id = string,
    subnet_ids                = list(string),
    vpc_id                    = string,
  })
  description = "The configuration for the cluster this is running in"
}

variable "disallow_search_engines" {
  description = "Whether the web server tells search engines not to index this instance."
  type        = bool
  nullable    = false
}

variable "apex_domain" {
  type        = string
  default     = null
  nullable    = true
  description = "Public domain of the docs.rs apex (e.g. `docs.rs`); enables crate subdomains below it. Needs `crate_subdomains` in `docs-rs-fastly`."
}

variable "web_count" {
  description = "Fixed desired number of web service tasks."
  type        = number
  nullable    = false

  validation {
    condition     = var.web_count >= 0 && floor(var.web_count) == var.web_count
    error_message = "Web count must be a non-negative integer."
  }
}

variable "web_config" {
  description = "Size of each web task. CPU units and memory (MiB) must be a valid Fargate combination and include the Datadog sidecars, which take 256 CPU units and 1024 MiB. The archive index cache (GiB) is on the gp3 volume for DOCSRS_PREFIX, 30 GiB larger than the cache, with the given IOPS and throughput (MiB/s)."
  type = object({
    cpu                     = number
    memory                  = number
    archive_index_cache_gib = number
    prefix_volume = object({
      iops       = number
      throughput = number
    })
  })
  nullable = false
}

variable "builder_count" {
  description = "Fixed desired capacity of the identical builder Auto Scaling group."
  type        = number
  nullable    = false

  validation {
    condition     = var.builder_count >= 0 && floor(var.builder_count) == var.builder_count
    error_message = "Builder count must be a non-negative integer."
  }
}

variable "watcher_enabled" {
  description = "Run the registry watcher service."
  type        = bool
  default     = true
  nullable    = false
}

variable "consistency_check_enabled" {
  description = "Run the scheduled daily database synchronization with the registry."
  type        = bool
  default     = true
  nullable    = false
}

variable "builder_config" {
  description = "Shared amd64 EC2, EBS, and build limits for every builder host."
  type = object({
    instance_type      = string
    volume_size        = optional(number, 64)
    volume_iops        = optional(number, 3000)
    volume_throughput  = optional(number, 125)
    build_memory_limit = optional(string, "2GiB")
  })
  nullable = false
}

variable "db_pool" {
  description = "DB connection pool (min idle / max size) per workload, set per environment."
  type = object({
    web     = object({ min_idle = number, max_size = number })
    watcher = object({ min_idle = number, max_size = number })
    builder = object({ min_idle = number, max_size = number })
  })
  nullable = false

  validation {
    condition     = alltrue([for p in values(var.db_pool) : p.min_idle >= 0 && p.min_idle <= p.max_size])
    error_message = "Each pool needs 0 <= min_idle <= max_size."
  }
}

variable "build_queue_graph_urls" {
  description = "URLs of the graphs shown on the docs.rs build queue page."
  type        = list(string)
  default     = []
  nullable    = false
}

variable "github_environment" {
  type        = string
  description = "The GitHub deployment environment used for GitHub Actions OIDC."
}

variable "datadog_environment" {
  type        = string
  nullable    = false
  description = "Datadog `env` tag for all docs.rs workloads."
}

variable "sentry_environment" {
  type        = string
  nullable    = false
  description = "Sentry environment name shared by all docs.rs workloads."

  validation {
    condition     = length(trimspace(var.sentry_environment)) > 0
    error_message = "The Sentry environment must not be empty."
  }
}

variable "sentry_traces_sample_rate" {
  type        = number
  default     = 0.001
  nullable    = false
  description = "Default Sentry trace sampling probability; docs.rs explicitly samples build transactions at 100%."

  validation {
    condition     = var.sentry_traces_sample_rate >= 0 && var.sentry_traces_sample_rate <= 1
    error_message = "The Sentry trace sample rate must be between 0 and 1."
  }
}

variable "s3_migration_enabled" {
  type        = bool
  description = "Enable manual S3 migration from a source bucket to the docs-rs storage bucket."
  default     = false
}

variable "s3_migration_source_bucket_name" {
  type        = string
  description = "Name of the source S3 bucket to copy from."
  default     = null
  nullable    = true
}

variable "s3_crr_enabled" {
  type        = bool
  description = "Enable cross-account S3 CRR from the legacy docs.rs bucket into this bucket."
  default     = false
}

variable "db_instance_class" {
  type        = string
  description = "The RDS instance class for the docs-rs database"
}

variable "db_storage" {
  type = object({
    allocated     = number
    max_allocated = number
  })
  nullable    = false
  description = "Initial storage and autoscaling limit in GiB. RDS storage can't be shrunk."
}

variable "db_parameters" {
  type        = map(string)
  default     = {}
  nullable    = false
  description = "Dynamic Postgres parameters that differ from the RDS defaults."
}

variable "builder_image_version" {
  type        = string
  default     = "latest"
  description = "Builder ECR image tag or sha256 digest. Changing it creates a launch-template version and refreshes EC2 hosts."
  validation {
    condition     = can(regex("^([A-Za-z0-9_][A-Za-z0-9_.-]{0,127}|sha256:[a-f0-9]{64})$", var.builder_image_version))
    error_message = "The builder image version must be an image tag or sha256 digest."
  }
}

variable "request_timeout_s" {
  type        = number
  description = "Web server request timeout (time until response headers) in seconds"

  validation {
    condition     = var.cluster_config.lb_idle_timeout_s > var.request_timeout_s
    error_message = "The cluster ALB idle timeout must be longer than request_timeout_s, or slow requests get a 504 from the ALB."
  }
}
