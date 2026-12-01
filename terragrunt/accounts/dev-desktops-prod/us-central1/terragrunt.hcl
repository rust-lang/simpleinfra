terraform {
  source = "../../../modules//dev-desktops-gcp"
}

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}

inputs = {
  project = "dev-desktops-prod"
  region  = "us-central1"
  zone    = "us-central1-b"
  instances = {
    "dev-desktop-us-2" = {
      # vCPUs: 32, RAM: 64 GiB, AMD Milan.
      instance_type = "c4d-highcpu-32"
      storage_type  = "hyperdisk-balanced"
      storage       = 2000
    }
  }
}
