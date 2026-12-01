terraform {
  source = "../../../modules//datadog-aws"
}

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}

inputs = {
  env            = "prod"
  s3_log_buckets = []

  datadog_archives = {
    bucket = "static-rust-lang-org-datadog-archives"
    services = {
      "static.rust-lang.org" = { service = "static.rust-lang.org" }
    }
  }
}
