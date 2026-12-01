terraform {
  source = "../../../modules//resource-group"
}

include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "azure" {
  path = find_in_parent_folders("azure-provider.hcl")
}

inputs = {
  resource_group_name = "dev-desktops-prod"
  location            = "West US 2"
}
