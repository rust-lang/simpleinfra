terraform {
  source = "../../../modules//resource-group"
}

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}

include "azure" {
  path           = find_in_parent_folders("azure-provider.hcl")
  merge_strategy = "deep"
}

inputs = {
  resource_group_name = "dev-desktops-prod"
  location            = "West US 2"
}
