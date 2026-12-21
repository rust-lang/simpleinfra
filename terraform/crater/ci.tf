module "ci_role" {
  source = "../shared/modules/gha-oidc-role"

  oidc_provider_arn = data.terraform_remote_state.shared.outputs.gha_oidc_arn
  org               = "rust-lang"
  repo              = "crater"
  environment       = "production"
}

resource "aws_iam_role_policy_attachment" "ci_role" {
  for_each = {
    ecr_push = module.ecr.policy_push_arn
    ecr_pull = module.ecr.policy_pull_arn
  }

  role       = module.ci_role.role.name
  policy_arn = each.value
}
