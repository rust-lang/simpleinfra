terraform {
  source = "../../../modules//dev-desktops-azure"
}

include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "azure" {
  path = find_in_parent_folders("azure-provider.hcl")
}

dependency "resource_group" {
  config_path = "../resource-group"
}

inputs = {
  resource_group_name = dependency.resource_group.outputs.name
  location            = "West Europe"
  instances           = {}
}
