resource "aws_iam_policy" "update_service" {
  name        = "ecs-update-triagebot"
  description = "Allow to redeploy and update triagebot"

  policy = <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowUpdate",
      "Effect": "Allow",
      "Action": [
        "ecs:UpdateService",
        "ecs:DescribeServices"
      ],
      "Resource": "${module.ecs_service.arn}"
    }
  ]
}
EOF
}

module "ci_role" {
  source = "../../modules/gha-oidc-role"

  oidc_provider_arn = var.oidc_provider_arn
  org               = "rust-lang"
  repo              = "triagebot"
  environment       = "production"
}

resource "aws_iam_role_policy_attachment" "ci_role" {
  for_each = {
    ecs      = aws_iam_policy.update_service.arn
    ecr_push = module.ecr.policy_push_arn
    ecr_pull = module.ecr.policy_pull_arn
  }

  role       = module.ci_role.role.name
  policy_arn = each.value
}

// Remove this user, its policy attachments and access key once triagebot's
// deploy workflow uses OIDC.
resource "aws_iam_user" "ci" {
  name = "ci--rust-lang--triagebot"
}

resource "aws_iam_user_policy_attachment" "ci_ecs" {
  user       = aws_iam_user.ci.name
  policy_arn = aws_iam_policy.update_service.arn
}

resource "aws_iam_user_policy_attachment" "ci_ecr_push" {
  user       = aws_iam_user.ci.name
  policy_arn = module.ecr.policy_push_arn
}

resource "aws_iam_user_policy_attachment" "ci_ecr_pull" {
  user       = aws_iam_user.ci.name
  policy_arn = module.ecr.policy_pull_arn
}

resource "aws_iam_access_key" "ci" {
  user = aws_iam_user.ci.name
}
