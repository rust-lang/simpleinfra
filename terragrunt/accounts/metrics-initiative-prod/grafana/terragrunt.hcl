terraform {
  source = "../../../..//terragrunt/modules/grafana"
}

include "root" {
  path = find_in_parent_folders("root.hcl")
}

inputs = {
  workspace_name = "metrics-initiative-prod"
}
