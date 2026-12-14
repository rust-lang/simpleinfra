resource "aws_iam_role" "ci_role" {
  name = "ci--${var.org}--${var.repo}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRoleWithWebIdentity"
        Principal = {
          Federated = var.oidc_provider_arn
        }
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:sub" = (var.environment != null ?
              "repo:${var.org}/${var.repo}:environment:${var.environment}" :
            "repo:${var.org}/${var.repo}:ref:refs/heads/${var.branch}")
          }
        }
      }
    ]
  })
}
