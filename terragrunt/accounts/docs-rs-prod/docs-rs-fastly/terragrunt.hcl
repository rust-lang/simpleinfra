# Production docs.rs Fastly service + NGWAF.
#
# TLS and DNS stay in `terraform/docs-rs`: the `docs.rs` zone is in the legacy
# account. The other resources were created by `terraform/docs-rs`, which now
# drops them with `removed` blocks; the `imports` file below adopts them here.

terraform {
  # Copy the whole repo: the WASM crate depends on crates/fastly-access-log.
  source = "${get_repo_root()}//terragrunt/modules/docs-rs-fastly"
}

include "root" {
  path = find_in_parent_folders("root.hcl")
}

locals {
  # Same ID as in terraform/team-members-fastly/users.tf.
  service_id = "PqekaQ4n2Cy4QOG85AjuAH"
  # TODO: `fastly config-store list` (store `docs_rs_config`)
  config_store_id = "TODO-config-store-id"
  # TODO: `fastly secret-store list` (store `docs_rs_secrets`)
  secret_store_id = "TODO-secret-store-id"

  ngwaf_workspace_id = "nAq6HXr6bLdWNT3wScMFYE"
}

inputs = {
  domain = "docs.rs"
  origin = {
    domain  = "docsrs.infra.rust-lang.org"
    use_ssl = false
  }
  first_byte_timeout_s = 120 # same as the legacy origin
  # "san jose", closest to the legacy EC2 origin in us-west-1.
  shield_pop  = "sjc-ca-us"
  datadog_env = "production"
  # Holds the legacy Datadog key (`/prod/docs-rs/datadog-api-key` in the legacy
  # account), copied by hand, so Fastly logs keep going to the same place.
  datadog_api_key_parameter = "/docs-rs/fastly-datadog-api-key"
  # Gives the existing `docs_rs_config` / `docs_rs_secrets` store names.
  store_name_prefix = "docs_rs"
}

# One-off adoption of the resources created by terraform/docs-rs and the
# NGWAF config created in the UI. Remove this block once applied.
generate "imports" {
  path      = "imports.tf"
  if_exists = "overwrite"
  contents  = <<-EOF
    import {
      to = fastly_service_compute.docs_rs
      id = "${local.service_id}"
    }
    import {
      to = fastly_configstore.docs_rs
      id = "${local.config_store_id}"
    }
    import {
      to = fastly_configstore_entries.docs_rs
      id = "${local.config_store_id}/entries"
    }
    import {
      to = fastly_secretstore.docs_rs
      id = "${local.secret_store_id}"
    }

    import {
      to = fastly_ngwaf_workspace.webapp
      id = "${local.ngwaf_workspace_id}"
    }

    # IDs below are from the Signal Sciences export of the same workspace.
    import {
      to = fastly_ngwaf_workspace_signal.rate_limit
      id = "${local.ngwaf_workspace_id}/s6N6HFz7Uo01lMNgkUttig"
    }
    import {
      to = fastly_ngwaf_workspace_signal.rate_limit_all_pages
      id = "${local.ngwaf_workspace_id}/eONVXZw48TYWrvnae5t2DL"
    }
    import {
      to = fastly_ngwaf_workspace_signal.rate_limit_cratesio
      id = "${local.ngwaf_workspace_id}/5zS10I3jIluobZgr3JcwnM"
    }
    import {
      to = fastly_ngwaf_workspace_rule.block_reliable_signals
      id = "${local.ngwaf_workspace_id}/6a8456b7362b927b27fa99de"
    }
    import {
      to = fastly_ngwaf_workspace_rule.exclude_privatefile_source_browser
      id = "${local.ngwaf_workspace_id}/6a8468fa9d6d41f696b70fe8"
    }
    import {
      to = fastly_ngwaf_workspace_rule.block_verified_bots_release_search
      id = "${local.ngwaf_workspace_id}/6ae08fcdcc120ad28c377a55"
    }
    import {
      to = fastly_ngwaf_workspace_rule.rate_limit
      id = "${local.ngwaf_workspace_id}/6a8459e80bdbddb028dbfb6f"
    }
    import {
      to = fastly_ngwaf_workspace_rule.rate_limit_all_pages
      id = "${local.ngwaf_workspace_id}/6ab545707a624d34b8553c5e"
    }
    import {
      to = fastly_ngwaf_workspace_rule.rate_limit_cratesio
      id = "${local.ngwaf_workspace_id}/6adb5b9e9db3219bbb7d5c0e"
    }

    import {
      for_each = toset(["CVE-2021-44228", "CVE-2025-55182", "CVE-2025-55183", "CVE-2025-55184", "CVE-2026-42945"])
      to       = fastly_ngwaf_virtual_patches.patches[each.key]
      id       = "${local.ngwaf_workspace_id}/${each.key}"
    }
  EOF
}
