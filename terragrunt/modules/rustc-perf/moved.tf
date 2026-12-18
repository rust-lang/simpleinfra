// This module was migrated from the legacy `terraform/rustc-perf` root module,
// whose state was copied as is. The legacy `ecs-task`, `ecs-service` and
// `gha-oidc-role` modules it used were inlined here, so their resources moved
// to the addresses below. These blocks can be removed once the migration has
// been applied.

moved {
  from = module.ecs_task.aws_cloudwatch_log_group.task
  to   = aws_cloudwatch_log_group.task
}

moved {
  from = module.ecs_task.aws_ecs_task_definition.task
  to   = aws_ecs_task_definition.task
}

moved {
  from = module.ecs_task.aws_iam_policy.task_execution
  to   = aws_iam_policy.task_execution
}

moved {
  from = module.ecs_task.aws_iam_role.task_execution
  to   = aws_iam_role.task_execution
}

moved {
  from = module.ecs_task.aws_iam_role_policy_attachment.task_execution
  to   = aws_iam_role_policy_attachment.task_execution
}

moved {
  from = module.ecs_service.aws_ecs_service.service
  to   = aws_ecs_service.service
}

moved {
  from = module.ecs_service.module.certificate
  to   = module.certificate
}

moved {
  from = module.ecs_service.aws_lb_listener_certificate.service
  to   = aws_lb_listener_certificate.service
}

moved {
  from = module.ecs_service.aws_lb_listener_rule.service
  to   = aws_lb_listener_rule.service
}

moved {
  from = module.ecs_service.aws_lb_target_group.service
  to   = aws_lb_target_group.service
}

moved {
  from = module.ecs_service.aws_route53_record.service["perf.rust-lang.org"]
  to   = aws_route53_record.service
}

moved {
  from = module.ci_role.aws_iam_role.ci_role
  to   = aws_iam_role.ci_role
}
