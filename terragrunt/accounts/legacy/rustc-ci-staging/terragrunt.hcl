terraform {
  source = "../../../modules//rustc-ci"
}

include "root" {
  path = find_in_parent_folders("root.hcl")
}

inputs = {
  repo = "bors-kindergarten"
  env  = "staging"
}
