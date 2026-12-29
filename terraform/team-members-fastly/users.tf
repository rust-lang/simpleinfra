locals {
  users = {
    "abi" = {
      login = "abibroom@rustfoundation.org"
      name  = "Abi Broom"
      role  = "billing"
    }
    "adam" = {
      login    = "adamharvey@rustfoundation.org"
      name     = "Adam Harvey"
      role     = "engineer"
      services = local.crates_io_service_ids
    }
    "david" = {
      login = "davidwood@rustfoundation.org"
      name  = "David Wood"
      role  = "superuser"
    }
    "jdn" = {
      login = "jdno@jdno.dev"
      name  = "Jan David Nose"
      role  = "superuser"
    }
    "jess" = {
      login    = "jessizen@rustfoundation.org"
      name     = "Jess Izen"
      role     = "engineer"
      services = local.crates_io_service_ids
    }
    "marcoieni" = {
      login = "marcoieni@rustfoundation.org"
      name  = "Marco Ieni"
      role  = "superuser"
    }
    "mark" = {
      login = "mark.simulacrum@gmail.com"
      name  = "Mark Rousskov"
      role  = "superuser"
    }
    "pietro" = {
      login = "pietro@pietroalbini.org"
      name  = "Pietro Albini"
      role  = "superuser"
    }
    "rustadmin" = {
      login = "admin@rust-lang.org"
      name  = "Rust Admin"
      role  = "superuser"
    }
    "rustfoundation" = {
      login = "infra@rustfoundation.org"
      name  = "Rust Foundation Infrastructure"
      role  = "superuser"
    }
    "syphar" = {
      login    = "denis@cornehl.org"
      name     = "Denis Cornehl"
      role     = "engineer"
      services = local.docs_rs_service_ids
    }
    "tobias" = {
      login    = "tobiasbieniek@rustfoundation.org"
      name     = "Tobias Bieniek"
      role     = "engineer"
      services = local.crates_io_service_ids
    }
    "ubiratan" = {
      login = "ubiratansoares@rustfoundation.org"
      name  = "Ubiratan Soares"
      role  = "superuser"
    }

    # Users enabled with Google SSO
    # For now we keep duplicate accounts while we rollout Google Workspace
    # We'll stick with SSO afterwards
    "ubiratan-sso" = {
      login = "ubiratansoares@rust-lang.org"
      name  = "Ubiratan Soares"
      role  = "superuser"
    }
    "marcoieni-sso" = {
      login = "marcoieni@rust-lang.org"
      name  = "Marco Ieni"
      role  = "superuser"
    }
    "jdn-sso" = {
      login = "jdno@rust-lang.org"
      name  = "Jan David Nose"
      role  = "superuser"
    }
    "mark-sso" = {
      login = "mark-simulacrum@rust-lang.org"
      name  = "Mark Rousskov"
      role  = "superuser"
    }
    "emily-sso" = {
      login = "emilyalbini@rust-lang.org"
      name  = "Emily Albini"
      role  = "superuser"
    }
  }

  crates_io_service_ids = [
    "yEvEoHsDVsUDRLd6ZTxipI", # crates.io
    "t5Ms9xHxvMQ0oX8vMs88DG", # index.crates.io
    "gEfRWQihVaQqh6vsPlY0H1", # static.crates.io

    "zEKt1p82mWliIlbTQh5Hl1", # staging.crates.io
    "k8I4J4zBUYdoQ0oJt98df7", # index.staging.crates.io
    "liljrvY3Xt0CzNk0mpuLa7", # static.staging.crates.io
  ]

  docs_rs_service_ids = [
    "PqekaQ4n2Cy4QOG85AjuAH", # docs.rs
    "SQDJTqXCCasWveVToeSK3X", # docs-rs-staging.rust-lang.net
  ]
}

resource "fastly_user" "users" {
  for_each = local.users

  login = each.value.login
  name  = each.value.name
  role  = each.value.role
}

# Assign service permissions to users
resource "fastly_service_authorization" "users_authorization" {
  # ... expands the list into positional args so `merge` can combine them.
  for_each = merge([
    # user_name identifies fastly_user.users entries; user holds optional services.
    for user_name, user in local.users : {
      for service_id in try(user.services, []) :
      "${user_name}:${service_id}" => {
        user       = user_name
        service_id = service_id
      }
    }
  ]...)

  user_id    = fastly_user.users[each.value.user].id
  service_id = each.value.service_id
  permission = "full"
}
