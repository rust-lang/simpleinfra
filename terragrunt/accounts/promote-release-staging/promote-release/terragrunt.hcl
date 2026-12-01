terraform {
  source = "../../../modules//promote-release"
}

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}

inputs = {
  env = "staging"
}
