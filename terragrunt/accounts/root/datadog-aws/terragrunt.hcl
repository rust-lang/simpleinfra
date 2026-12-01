terraform {
  source = "../../../modules//datadog-aws"
}

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}

# CloudTrail must be enabled before enabling log forwarding to Datadog.
dependency "organization_cloudtrail" {
  config_path = "../organization-cloudtrail"
}

inputs = {
  datadog_forwarder_arns = [dependency.organization_cloudtrail.outputs.datadog_forwarder_arn]
  datadog_log_sources    = dependency.organization_cloudtrail.outputs.datadog_log_sources
  env                    = "prod"
}
