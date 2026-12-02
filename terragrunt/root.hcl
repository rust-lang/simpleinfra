locals {
  account_file = find_in_parent_folders("account.json")
  aws          = jsondecode(file(local.account_file)).aws

  # Directory containing account.json, e.g. ".../accounts/legacy/".
  account_dir = "${dirname(local.account_file)}/"

  # This unit's path inside the account directory, e.g. "rustup-prod/rustup".
  state_name = trimprefix(get_terragrunt_dir(), local.account_dir)

  # Terragrunt's get_aws_account_id() can't use a specific AWS profile, so the
  # account ID comes from the AWS CLI instead.
  account_id = trimspace(run_cmd(
    "--terragrunt-quiet", "aws", "sts", "get-caller-identity",
    "--profile", local.aws.profile, "--output", "text", "--query", "Account"
  ))
}

terraform_version_constraint = ">= 1.10"

# Units use the module named like their directory (e.g. a "wiz" unit uses
# modules/wiz), unless they set their own terraform.source. Only
# terragrunt/modules is copied, so modules may only reference files inside it.
terraform {
  source = "${get_parent_terragrunt_dir()}/modules//${basename(get_terragrunt_dir())}"
}

remote_state {
  backend = "s3"
  generate = {
    path      = "terragrunt-generated-backend.tf"
    if_exists = "overwrite_terragrunt"
  }
  config = {
    profile      = local.aws.profile
    bucket       = "terraform-state-${local.account_id}"
    use_lockfile = true
    region       = "us-east-1"
    key          = "${local.state_name}.tfstate"
  }
}

# The unaliased default `aws` provider uses the account's default_region. Each
# of the optional extra_regions gets a provider aliased after the region name,
# e.g. `aws.us-east-1`.
generate "providers" {
  path      = "terragrunt-generated-provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<EOT

provider "aws" {
  region  = "${local.aws.default_region}"
  profile = "${local.aws.profile}"
}
%{for region in try(local.aws.extra_regions, [])~}

provider "aws" {
  region  = "${region}"
  profile = "${local.aws.profile}"
  alias   = "${region}"
}
%{endfor~}
EOT
}
