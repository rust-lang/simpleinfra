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

// Remove this user, its access key and policy attachments once Crater's
// deploy workflow uses OIDC.
resource "aws_iam_user" "ci" {
  name = "ci--rust-lang--crater"
}

resource "aws_iam_access_key" "ci" {
  user = aws_iam_user.ci.name
}

resource "aws_iam_user_policy_attachment" "ci_push" {
  user       = aws_iam_user.ci.name
  policy_arn = module.ecr.policy_push_arn
}

resource "aws_iam_user_policy_attachment" "ci_pull" {
  user       = aws_iam_user.ci.name
  policy_arn = module.ecr.policy_pull_arn
}
