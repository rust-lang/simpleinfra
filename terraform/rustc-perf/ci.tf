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

  oidc_provider_arn = data.terraform_remote_state.shared.outputs.gha_oidc_arn
  org               = "rust-lang"
  repo              = "rustc-perf"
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
