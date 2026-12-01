terraform {
  source = "../../../../..//terragrunt/modules/rustup"
}

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}

inputs = {
  builds_domain_name = "rustup-builds.rust-lang.org"
}
