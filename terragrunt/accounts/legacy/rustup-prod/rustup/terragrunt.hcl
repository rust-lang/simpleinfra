terraform {
  source = "../../../../..//terragrunt/modules/rustup"
}

include "root" {
  path = find_in_parent_folders("root.hcl")
}

inputs = {
  builds_domain_name = "rustup-builds.rust-lang.org"
}
