# Production docs.rs is still managed by `terraform/docs-rs`, which duplicates
# this configuration and builds the same `compute/` package. Resource addresses
# match it, so its state could later be moved here 1:1.

locals {
  # Resource link names the WASM code opens; must match `compute/src/main.rs`.
  secret_store_link_name = "docs_rs_secrets"
  config_store_link_name = "docs_rs_config"
}

data "aws_ssm_parameter" "datadog_api_key" {
  name = var.datadog_api_key_parameter
}

data "external" "package" {
  program     = ["bash", "terraform-external-build.sh"]
  working_dir = "./compute/bin"
}

data "fastly_package_hash" "package" {
  filename = data.external.package.result.path
}

resource "fastly_configstore" "docs_rs" {
  name = "${var.store_name_prefix}_config"
}

resource "fastly_configstore_entries" "docs_rs" {
  store_id = fastly_configstore.docs_rs.id
  entries = merge(
    {
      # max age for HSTS header.
      hsts_max_age = tostring(var.hsts_max_age)

      # Datadog `env` tag for application and access logs.
      datadog_env = var.datadog_env

      ngwaf_corp      = "rust_foundation"
      ngwaf_workspace = fastly_ngwaf_workspace.webapp.id
    },
    # https://www.fastly.com/documentation/guides/getting-started/hosts/shielding/
    # caveats:
    # https://www.fastly.com/documentation/guides/getting-started/hosts/shielding/#caveats-of-shielding
    # Our compute handler contains fallback logic in case of errors where we would directly
    # call the origin.
    # So if things break, set `shield_pop = null`.
    var.shield_pop == null ? {} : { shield_pop = var.shield_pop },
  )

  # manage config entries only via terraform, manual changes will be overwritten on next apply
  manage_entries = true
}

resource "fastly_service_compute" "docs_rs" {
  name = var.domain

  # The package reads `datadog_env` from the config store, so the entries must
  # exist before a new package is activated.
  depends_on = [fastly_configstore_entries.docs_rs]

  logging_datadog {
    name   = "application_logs"
    token  = data.aws_ssm_parameter.datadog_api_key.value
    region = "US"
  }

  logging_datadog {
    name   = "access_logs"
    token  = data.aws_ssm_parameter.datadog_api_key.value
    region = "US"
  }

  domain {
    name = var.domain
  }

  # crate subdomains (`<crate>.<domain>`), only served when the web server has `DOCSRS_APEX_URL` set.
  dynamic "domain" {
    for_each = var.crate_subdomains ? ["*.${var.domain}"] : []
    content {
      name = domain.value
    }
  }

  backend {
    name = "docs_rs_origin"

    address       = var.origin.domain
    override_host = var.origin.domain

    between_bytes_timeout = 10000  # ms -> 10s
    connect_timeout       = 10000  # ms -> 10s
    first_byte_timeout    = 120000 # ms -> 120s -> same as origin
    keepalive_time        = 60     # s

    use_ssl           = var.origin.use_ssl
    port              = var.origin.use_ssl ? 443 : 80
    ssl_cert_hostname = var.origin.use_ssl ? var.origin.domain : null
  }

  product_enablement {
    domain_inspector = true

    ddos_protection {
      enabled = true
      mode    = "block"
    }

    # Next generation WAF
    ngwaf {
      enabled      = true
      workspace_id = fastly_ngwaf_workspace.webapp.id
    }
  }

  resource_link {
    name        = local.secret_store_link_name
    resource_id = fastly_secretstore.docs_rs.id
  }

  resource_link {
    name        = local.config_store_link_name
    resource_id = fastly_configstore.docs_rs.id
  }

  package {
    filename         = data.external.package.result.path
    source_code_hash = data.fastly_package_hash.package.hash
  }
}

# Read by the docs-rs unit (watcher, builders, admin) to purge this service.
# A dependency would be a cycle: this unit already depends on docs-rs.
resource "aws_ssm_parameter" "service_sid" {
  name  = "/docs-rs/fastly-service-sid-web"
  type  = "String"
  value = fastly_service_compute.docs_rs.id
}

# Values for secrets should be set manually in the Fastly web interface:
# `origin-auth`: random value shared between edge and shield POPs.
resource "fastly_secretstore" "docs_rs" {
  name = "${var.store_name_prefix}_secrets"
}

module "fastly_tls_subscription_globalsign_docs_rs" {
  source = "../fastly-tls-subscription"

  certificate_authority = "globalsign"
  aws_route53_zone_id   = var.zone_id

  domains = concat([var.domain], var.crate_subdomains ? ["*.${var.domain}"] : [])

  depends_on = [fastly_service_compute.docs_rs]
}

data "fastly_tls_configuration" "docs_rs_tls" {
  id = module.fastly_tls_subscription_globalsign_docs_rs.tls_configuration_id
}

resource "aws_route53_record" "webapp_apex" {
  for_each = toset(["AAAA", "A"])
  zone_id  = var.zone_id
  name     = var.domain
  type     = each.value
  ttl      = 60

  records = [for dns_record in data.fastly_tls_configuration.docs_rs_tls.dns_records : dns_record.record_value if dns_record.record_type == each.value]
}

# Explicit records in the zone take precedence over the wildcard, and hide the
# crate subdomain of the same name: on staging, the ALB's `ecs.` record makes
# `ecs.<domain>` unreachable for a crate called `ecs`. Fine for test envs; a
# production zone must not hold any other records next to the wildcard.
resource "aws_route53_record" "webapp_wildcard" {
  for_each = var.crate_subdomains ? toset(["AAAA", "A"]) : toset([])
  zone_id  = var.zone_id
  name     = "*.${var.domain}"
  type     = each.value
  ttl      = 60

  records = [for dns_record in data.fastly_tls_configuration.docs_rs_tls.dns_records : dns_record.record_value if dns_record.record_type == each.value]
}
