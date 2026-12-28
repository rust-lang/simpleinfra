# The Fastly service and NGWAF workspace moved to the terragrunt unit
# terragrunt/accounts/docs-rs-prod/docs-rs-fastly, which imports them.
# TLS and DNS stay here, in fastly.tf, next to the `docs.rs` zone.
# Forget them here without destroying. Delete this file once applied.

removed {
  from = fastly_service_compute.docs_rs
  lifecycle {
    destroy = false
  }
}

removed {
  from = fastly_configstore.docs_rs
  lifecycle {
    destroy = false
  }
}

removed {
  from = fastly_configstore_entries.docs_rs
  lifecycle {
    destroy = false
  }
}

removed {
  from = fastly_secretstore.docs_rs
  lifecycle {
    destroy = false
  }
}

removed {
  from = fastly_ngwaf_workspace.webapp
  lifecycle {
    destroy = false
  }
}
