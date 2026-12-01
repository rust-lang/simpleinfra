terraform {
  source = "../../../modules//dns-zone"
}

include "root" {
  path = find_in_parent_folders("root.hcl")
}

inputs = {
  name = "docs-rs-prod.rust-lang.net"
}
