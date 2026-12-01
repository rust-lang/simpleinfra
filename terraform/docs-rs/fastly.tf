locals {
  secret_store_name = "docs_rs_secrets"
  config_store_name = "docs_rs_config"
}

data "aws_ssm_parameter" "datadog_api_key" {
  name = "/prod/docs-rs/datadog-api-key"
}

locals {
  # The WASM code is shared with the terragrunt `docs-rs-fastly` module.
  compute_module_dir = "../../terragrunt/modules/docs-rs-fastly"
  # The build script returns a path relative to the module directory.
  package_path = "${local.compute_module_dir}/${trimprefix(data.external.package.result.path, "./")}"
}

data "external" "package" {
  program     = ["bash", "terraform-external-build.sh"]
  working_dir = "${local.compute_module_dir}/compute/bin"
}

data "fastly_package_hash" "package" {
  filename = local.package_path
}

resource "fastly_configstore" "docs_rs" {
  name = local.config_store_name
}

resource "fastly_configstore_entries" "docs_rs" {
  store_id = fastly_configstore.docs_rs.id
  entries = {
    # https://www.fastly.com/documentation/guides/getting-started/hosts/shielding/
    # caveats:
    # https://www.fastly.com/documentation/guides/getting-started/hosts/shielding/#caveats-of-shielding
    # Our compute handler contains fallback logic in case of errors where we would directly
    # call the origin.
    # So if things break, just remove this entry.

    # this is the "san jose" shield location, closest to our EC2 server in AWS us-west1 (north california)
    shield_pop = "sjc-ca-us"

    # max age for HSTS header.
    # should be less for test / staging environments
    hsts_max_age = "31557600"

    # Datadog `env` tag for application and access logs.
    datadog_env = "production"

    ngwaf_corp      = "rust_foundation"
    ngwaf_workspace = fastly_ngwaf_workspace.webapp.id
  }

  # manage config entries only via terraform, manual changes will be overwritten on next apply
  manage_entries = true
}

resource "fastly_service_compute" "docs_rs" {
  name = local.domain_name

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
    name = local.domain_name
  }

  backend {
    name = "docs_rs_origin"

    address       = local.origin
    override_host = local.origin

    between_bytes_timeout = 10000  # ms -> 10s
    connect_timeout       = 10000  # ms -> 10s
    first_byte_timeout    = 120000 # ms -> 120s -> same as origin
    keepalive_time        = 60     # s

    use_ssl = false
    port    = 80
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
    name        = local.secret_store_name
    resource_id = fastly_secretstore.docs_rs.id
  }

  resource_link {
    name        = local.config_store_name
    resource_id = fastly_configstore.docs_rs.id
  }

  package {
    filename         = local.package_path
    source_code_hash = data.fastly_package_hash.package.hash
  }
}

# Values for secrets should be set manually in the Fastly web interface
resource "fastly_secretstore" "docs_rs" {
  name = local.secret_store_name
}

# I installed the same module twice because the first time I created it with just one domain
# and I can't edit it anymore.
module "fastly_tls_subscription_globalsign_docs_rs" {
  source = "../fastly-tls-subscription"

  certificate_authority = "globalsign"
  aws_route53_zone_id   = data.aws_route53_zone.webapp.id

  domains = [
    local.domain_name,
  ]

  depends_on = [fastly_service_compute.docs_rs]
}

data "fastly_tls_configuration" "docs_rs_tls" {
  id = module.fastly_tls_subscription_globalsign_docs_rs.tls_configuration_id
}

resource "aws_route53_record" "webapp_apex" {
  for_each = toset(["AAAA", "A"])
  zone_id  = data.aws_route53_zone.webapp.id
  name     = local.domain_name
  type     = each.value
  ttl      = 60

  records = [for dns_record in data.fastly_tls_configuration.docs_rs_tls.dns_records : dns_record.record_value if dns_record.record_type == each.value]
}
