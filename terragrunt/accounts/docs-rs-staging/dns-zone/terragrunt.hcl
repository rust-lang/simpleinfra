terraform {
  source = "../../../modules//dns-zone"
}

include "root" {
  path = find_in_parent_folders("root.hcl")
}

inputs = {
  name = "docs-rs-staging.rust-lang.net"
}
