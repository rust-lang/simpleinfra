terraform {
  source = "../../../..//terragrunt/modules/crates-io-logs"
}

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}

inputs = {
  bucket_account = 890664054962
  bucket_arn     = "arn:aws:s3:::rust-staging-crates-io-logs"
}
