terraform {
  source = "../../../modules//dev-desktops-azure"
}

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}

include "azure" {
  path           = find_in_parent_folders("azure-provider.hcl")
  merge_strategy = "deep"
}

dependency "resource_group" {
  config_path = "../resource-group"
}

inputs = {
  resource_group_name = dependency.resource_group.outputs.name
  location            = "West Europe"
  instances           = {}
}
