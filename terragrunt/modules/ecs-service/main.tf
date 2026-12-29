resource "aws_ecs_service" "service" {
  name             = var.name
  cluster          = var.cluster_config.cluster_id
  task_definition  = var.task_arn
  desired_count    = var.tasks_count
  launch_type      = "FARGATE"
  platform_version = var.platform_version

  deployment_minimum_healthy_percent = var.deployment_minimum_healty_percent
  deployment_maximum_percent         = var.deployment_maximum_percent

  deployment_configuration {
    strategy             = var.linear_deployment == null ? "ROLLING" : "LINEAR"
    bake_time_in_minutes = try(var.linear_deployment.bake_time_minutes, null)

    dynamic "linear_configuration" {
      for_each = var.linear_deployment == null ? [] : [var.linear_deployment]
      content {
        step_percent              = linear_configuration.value.step_percent
        step_bake_time_in_minutes = linear_configuration.value.step_bake_time_minutes
      }
    }
  }

  health_check_grace_period_seconds = var.health_check_grace_period_seconds

  enable_ecs_managed_tags = true

  load_balancer {
    target_group_arn = aws_lb_target_group.service.arn
    container_name   = var.http_container
    container_port   = var.http_port

    dynamic "advanced_configuration" {
      for_each = var.linear_deployment == null ? [] : [1]
      content {
        alternate_target_group_arn = aws_lb_target_group.alternate[0].arn
        production_listener_rule   = aws_lb_listener_rule.service.arn
        role_arn                   = aws_iam_role.load_balancer[0].arn
      }
    }
  }

  network_configuration {
    subnets = var.cluster_config.subnet_ids
    security_groups = concat(
      [var.cluster_config.service_security_group_id],
      var.additional_security_group_ids,
    )
    // TODO: We assign a public IP address so that the service communicate
    // to all the services it needs (e.g., SSM and ECR). Eventually, we'd
    // like to shut down public access to the ecs service, but the work
    // around is tediuous.
    assign_public_ip = true
  }

  depends_on = [aws_iam_role_policy_attachment.load_balancer]
}
