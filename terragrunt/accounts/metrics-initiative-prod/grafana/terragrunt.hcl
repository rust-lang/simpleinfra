terraform {
  source = "../../../..//terragrunt/modules/grafana"
}

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}

inputs = {
  workspace_name = "metrics-initiative-prod"
}