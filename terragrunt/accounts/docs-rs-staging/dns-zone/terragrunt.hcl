terraform {
  source = "../../../modules//dns-zone"
}

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}

inputs = {
  name = "docs-rs-staging.rust-lang.net"
}
