locals {
  # Existing token shared by the registry watcher and builders.
  github_token_parameter = "/docs-rs/github-access-token"
  github_token_arn       = data.aws_ssm_parameter.github_token.arn
  sentry_dsn_parameter   = "/docs-rs/sentry-dsn"

  # Each account uses the same Datadog parameter name.
  datadog = {
    api_key_parameter_arn = data.aws_ssm_parameter.datadog.arn
    environment           = var.datadog_environment
  }

  # Shared defaults for docs.rs containers. Tasks can merge in their own
  # environment settings or override these defaults as needed.
  common_environment = {
    DOCSRS_PREFIX              = "/tmp"
    DOCSRS_STORAGE_BACKEND     = "s3"
    DOCSRS_S3_BUCKET           = aws_s3_bucket.storage.id
    S3_REGION                  = aws_s3_bucket.storage.region
    DOCSRS_AWS_SDK_MAX_RETRIES = "10"
    DOCSRS_LOG                 = "info"
    DOCSRS_LOG_FORMAT          = "json"
    RUST_BACKTRACE             = "1"
    SENTRY_ENVIRONMENT         = var.sentry_environment
    SENTRY_TRACES_SAMPLE_RATE  = tostring(var.sentry_traces_sample_rate)
  }

  # Purges CDN surrogate keys. Only the watcher, builders and admin/release tasks purge.
  fastly_computed_secrets = var.fastly_purge_enabled ? {
    DOCSRS_FASTLY_API_TOKEN       = data.aws_ssm_parameter.fastly_api_token[0].arn
    DOCSRS_FASTLY_SERVICE_SID_WEB = data.aws_ssm_parameter.fastly_service_sid[0].arn
  } : {}

  common_computed_secrets = {
    DOCSRS_DATABASE_URL       = aws_ssm_parameter.connection_url.arn
    DOCSRS_REGISTRY_API_TOKEN = data.aws_ssm_parameter.registry_api_token.arn
    SENTRY_DSN                = data.aws_ssm_parameter.sentry_dsn.arn
  }
}

resource "aws_ssm_parameter" "connection_url" {
  name  = "/docs-rs/database-url"
  type  = "SecureString"
  value = "postgres://${local.docs_rs_username}:${random_password.db.result}@${aws_db_instance.db.address}/${local.docs_rs_db_name}?sslmode=require"
}

# Only the ARN is needed; do not decrypt the token during Terraform runs.
data "aws_ssm_parameter" "github_token" {
  name            = local.github_token_parameter
  with_decryption = false
}

# Supply the crates.io API token in each account's Parameter Store, outside
# Terraform. Only the ARN is needed; do not decrypt the token during Terraform runs.
data "aws_ssm_parameter" "registry_api_token" {
  name            = "/docs-rs/registry-api-token"
  with_decryption = false
}

# Supply the DSN in each account's Parameter Store, outside Terraform.
data "aws_ssm_parameter" "sentry_dsn" {
  name            = local.sentry_dsn_parameter
  with_decryption = false
}

# Fastly automation token with `purge_select` scope for this environment's service,
# created by a Fastly superuser and stored in each account's Parameter Store,
# outside Terraform. Only the ARN is needed; do not decrypt it during Terraform runs.
data "aws_ssm_parameter" "fastly_api_token" {
  count           = var.fastly_purge_enabled ? 1 : 0
  name            = "/docs-rs/fastly-api-token"
  with_decryption = false
}

# Written by the docs-rs-fastly unit, which must be applied first.
data "aws_ssm_parameter" "fastly_service_sid" {
  count           = var.fastly_purge_enabled ? 1 : 0
  name            = "/docs-rs/fastly-service-sid-web"
  with_decryption = false
}

# Retrieve only metadata; Fargate execution roles and builder bootstrap fetch the key.
data "aws_ssm_parameter" "datadog" {
  name            = "/docs-rs/datadog-api-key"
  with_decryption = false
}
