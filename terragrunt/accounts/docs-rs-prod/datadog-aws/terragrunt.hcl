terraform {
  source = "../../../modules//datadog-aws"
}

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}

inputs = {
  env = "prod"

  datadog_archives = {
    bucket = "docs-rs-datadog-archives"
    services = {
      "docs.rs-nginx" = { service = "\"docs.rs nginx\"" }
    }
  }
}
