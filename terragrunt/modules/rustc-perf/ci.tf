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
      "Resource": "${aws_ecs_service.service.id}"
    }
  ]
}
EOF
}

// OIDC role assumed by rustc-perf's GitHub Actions deploy workflow to push the
// image to ECR and redeploy the ECS service. Only jobs running in rustc-perf's
// `production` environment can assume it.
//
// The role is defined here instead of with the `gha-oidc-role` module, which
// would rename it and change the ARN used by rustc-perf's deploy workflow.
resource "aws_iam_role" "ci_role" {
  name = "ci--rust-lang--rustc-perf"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRoleWithWebIdentity"
        Principal = {
          Federated = data.terraform_remote_state.shared.outputs.gha_oidc_arn
        }
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:sub" = "repo:rust-lang/rustc-perf:environment:production"
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "ci_role" {
  for_each = {
    ecs      = aws_iam_policy.update_service.arn
    ecr_push = module.ecr.policy_push_arn
    ecr_pull = module.ecr.policy_pull_arn
  }

  role       = aws_iam_role.ci_role.name
  policy_arn = each.value
}
