resource "aws_ecs_service" "service" {
  name             = var.name
  cluster          = var.cluster_config.cluster_id
  task_definition  = var.task_arn
  desired_count    = var.tasks_count
  launch_type      = "FARGATE"
  platform_version = var.platform_version

  deployment_minimum_healthy_percent = var.deployment_minimum_healty_percent
  deployment_maximum_percent         = var.deployment_maximum_percent

  health_check_grace_period_seconds = var.health_check_grace_period_seconds

  enable_ecs_managed_tags = true

  load_balancer {
    target_group_arn = aws_lb_target_group.service.arn
    container_name   = var.http_container
    container_port   = var.http_port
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

  dynamic "volume_configuration" {
    for_each = var.ebs_volume[*]
    content {
      name = volume_configuration.value.name
      managed_ebs_volume {
        role_arn         = aws_iam_role.infrastructure[0].arn
        volume_type      = "gp3"
        file_system_type = "ext4"
        size_in_gb       = volume_configuration.value.size_gib
        iops             = volume_configuration.value.iops
        throughput       = volume_configuration.value.throughput
      }
    }
  }

  // Without these permissions ECS can't create the volumes, or delete them
  // when tasks stop.
  depends_on = [aws_iam_role_policy_attachment.infrastructure_volumes]
}

// IAM Role used by ECS itself to manage the EBS volumes of the tasks.
resource "aws_iam_role" "infrastructure" {
  count = var.ebs_volume == null ? 0 : 1

  name = "ecs-infrastructure--${var.name}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ECS"
        Effect = "Allow"
        Action = "sts:AssumeRole"
        Principal = {
          Service = "ecs.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "infrastructure_volumes" {
  count = var.ebs_volume == null ? 0 : 1

  role       = aws_iam_role.infrastructure[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSInfrastructureRolePolicyForVolumes"
}
