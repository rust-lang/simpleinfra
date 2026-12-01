terraform {
  source = "../../../..//terragrunt/modules/docs-rs-event-queue"
}

include "root" {
  path           = find_in_parent_folders("root.hcl")
  merge_strategy = "deep"
}
