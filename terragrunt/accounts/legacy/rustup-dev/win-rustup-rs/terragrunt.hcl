terraform {
  source = "../../../../..//terragrunt/modules/win-rustup-rs"
}

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}

inputs = {
  domain_name   = "dev-win.rustup.rs"
  static_bucket = "dev-static-rust-lang-org"
}
