terraform {
  source = "../../../..//terragrunt/modules/ci-runners"
}

include "root" {
  path = find_in_parent_folders("root.hcl")
}

inputs = {
  code_connection_name = "staging-gh-connection"
  repository           = "rust-lang/aws-runners-test"
  // bors-staging account ID
  executor_account_id = "392478027976"
}
