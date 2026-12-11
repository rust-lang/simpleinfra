output "ci_role_arn" {
  value       = aws_iam_role.ci_role.arn
  description = "ARN of the IAM role assumed by rustc-perf's GitHub Actions deploy workflow."
}
