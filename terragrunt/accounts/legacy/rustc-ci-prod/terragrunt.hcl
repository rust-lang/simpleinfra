terraform {
  source = "../../../modules//rustc-ci"
}

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}

inputs = {
  env                = "prod"
  repo               = "rust"
  caches_bucket      = "rust-lang-ci-sccache2"
  artifacts_bucket   = "rust-lang-ci2"
  artifacts_domain   = "ci-artifacts.rust-lang.org"
  caches_domain      = "ci-caches.rust-lang.org"
  inventories_bucket = "rust-inventories"
}
