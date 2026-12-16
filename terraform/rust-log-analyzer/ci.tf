module "ci_role" {
  source = "../shared/modules/gha-oidc-role"

  oidc_provider_arn = data.terraform_remote_state.shared.outputs.gha_oidc_arn
  org               = "rust-lang"
  repo              = "rust-log-analyzer"
  environment       = "production"
}

resource "aws_iam_role_policy_attachment" "ci_ecr" {
  for_each = module.rla.ecr_policy_arns

  role       = module.ci_role.role.name
  policy_arn = each.value
}

resource "aws_iam_role_policy" "update_service" {
  name = "update-ecs-service"
  role = module.ci_role.role.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ecs:UpdateService", "ecs:DescribeServices"]
        Resource = module.rla.ecs_service_arn
      }
    ]
  })
}
