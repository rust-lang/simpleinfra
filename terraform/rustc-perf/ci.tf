resource "aws_iam_policy" "update_service" {
  name        = "ecs-update-rustc-perf"
  description = "Allow to redeploy and update rustc-perf"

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

// OIDC role assumed by rustc-perf's GitHub Actions deploy workflow to push the
// image to ECR and redeploy the ECS service. Only jobs running in rustc-perf's
// `production` environment can assume it.
module "ci_role" {
  source = "../shared/modules/gha-oidc-role"

  org         = "rust-lang"
  repo        = "rustc-perf"
  environment = "production"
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

// Deprecated in favor of the OIDC role above. Remove this user, its policy
// attachments, access key and SSM parameter once rustc-perf's deploy workflow
// uses OIDC.
resource "aws_iam_user" "ci" {
  name = "ci--rust-lang--rustc-perf"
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

resource "aws_ssm_parameter" "ci_access_key" {
  name  = "/iam-users/${aws_iam_access_key.ci.user}/access-keys/${aws_iam_access_key.ci.id}"
  value = aws_iam_access_key.ci.secret

  type = "SecureString"
}
