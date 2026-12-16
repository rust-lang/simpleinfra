output "ci_role_arn" {
  value       = module.ci_role.role.arn
  description = "ARN of the IAM role assumed by rust-log-analyzer's GitHub Actions deploy workflow."
}
