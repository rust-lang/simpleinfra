# Root configuration for the units of Google Cloud accounts. Unlike root.hcl it
# needs no AWS account or credentials: the state is stored in a GCS bucket.
# `state_name` and the default module source mirror root.hcl: keep them in sync.

locals {
  account_file = find_in_parent_folders("account.json")
  gcp          = jsondecode(file(local.account_file)).gcp

  # Directory containing account.json, e.g. ".../accounts/assets-backup-prod/".
  account_dir = "${dirname(local.account_file)}/"

  # This unit's path inside the account directory, e.g. "assets-backup".
  state_name = trimprefix(get_terragrunt_dir(), local.account_dir)
}

terraform_version_constraint = ">= 1.10"

# Units use the module named like their directory (e.g. an "assets-backup" unit
# uses modules/assets-backup), unless they set their own terraform.source. Only
# terragrunt/modules is copied, so modules may only reference files inside it.
terraform {
  source = "${get_parent_terragrunt_dir()}/modules//${basename(get_terragrunt_dir())}"
}

# Each unit's state is the object "<state_name>/default.tfstate" in the
# account's state bucket. The bucket must already exist: without `project` and
# `location` here, Terragrunt can't create it.
remote_state {
  backend = "gcs"
  generate = {
    path      = "terragrunt-generated-backend.tf"
    if_exists = "overwrite_terragrunt"
  }
  config = {
    bucket = local.gcp.state_bucket
    prefix = local.state_name
  }
}

# No `google` provider is generated: the provider authenticates with
# Application Default Credentials, and modules set the project themselves.
