terraform {
  source = "../../../..//terragrunt/modules/gha-self-hosted-images"
}

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}
