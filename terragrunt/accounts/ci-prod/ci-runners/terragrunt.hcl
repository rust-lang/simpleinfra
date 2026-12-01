terraform {
  source = "../../../..//terragrunt/modules/ci-runners"
}

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}

inputs = {
  code_connection_name = "rust-lang-prod-gh-connection"
  repository           = "rust-lang/rust"
  executor_account_id  = "351621253146"
}
