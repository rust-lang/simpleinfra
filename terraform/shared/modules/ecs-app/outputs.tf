output "role_id" {
  value = aws_iam_role.task.id
}

output "ecs_service_arn" {
  value = module.ecs_service.arn
}

output "ecr_policy_arns" {
  value = {
    push = module.ecr.policy_push_arn
    pull = module.ecr.policy_pull_arn
  }
}
