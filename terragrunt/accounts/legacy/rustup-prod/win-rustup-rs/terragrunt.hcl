terraform {
  source = "../../../../..//terragrunt/modules/win-rustup-rs"
}

include "root" {
  path = find_in_parent_folders("root.hcl")
}

inputs = {
  domain_name   = "win.rustup.rs"
  static_bucket = "static-rust-lang-org"
}
