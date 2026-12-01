terraform {
  source = "../../../modules//organization-cloudtrail"
}

include "root" {
  path = find_in_parent_folders("root.hcl")
}

# CloudTrail trusted access must be enabled before creating an organization trail.
dependencies {
  paths = ["../aws-organization"]
}
