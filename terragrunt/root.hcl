locals {
  account_file = find_in_parent_folders("account.json")
  aws          = jsondecode(file(local.account_file)).aws

  # Directory containing account.json, e.g. ".../accounts/legacy/".
  account_dir = "${dirname(local.account_file)}/"

  # This unit's path inside the account directory, e.g. "rustup-prod/rustup".
  state_name = trimprefix(get_terragrunt_dir(), local.account_dir)

  # Terragrunt's get_aws_account_id() can't use a specific AWS profile, so the
  # account ID comes from the AWS CLI instead. Accounts without a profile use
  # the ambient credentials.
  profile_args = local.aws.profile == null ? [] : ["--profile", local.aws.profile]
  account_id = trimspace(run_cmd(
    "--terragrunt-quiet", "aws", "sts", "get-caller-identity",
    concat(local.profile_args, ["--output", "text", "--query", "Account"])...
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

generate "providers" {
  path      = "terragrunt-generated-provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<EOT
%{for region in local.aws.regions~}

provider "aws" {
  region = "${region.region}"
%{if local.aws.profile != null~}
  profile = "${local.aws.profile}"
%{endif~}
%{if can(region.alias)~}
  alias = "${region.alias}"
%{endif~}
}
%{endfor~}
EOT
}
