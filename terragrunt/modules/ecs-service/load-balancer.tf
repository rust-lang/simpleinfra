resource "aws_lb_listener_rule" "service" {
  listener_arn = var.cluster_config.lb_listener_arn

  action {
    type             = "forward"
    target_group_arn = var.linear_deployment == null ? aws_lb_target_group.service.arn : null

    // ECS requires both target groups on the rule, with only one getting traffic.
    dynamic "forward" {
      for_each = var.linear_deployment == null ? [] : [1]
      content {
        target_group {
          arn    = aws_lb_target_group.service.arn
          weight = 100
        }
        target_group {
          arn    = aws_lb_target_group.alternate[0].arn
          weight = 0
        }
      }
    }
  }

  condition {
    host_header {
      values = var.domains
    }
  }

  lifecycle {
    // ECS shifts the weights during linear deployments, and the live target
    // group alternates with each one. Resetting them would cause an outage.
    ignore_changes = [action[0].forward[0].target_group]
  }
}

resource "aws_lb_target_group" "service" {
  name        = var.name
  vpc_id      = var.cluster_config.vpc_id
  target_type = "ip"

  port     = var.http_port
  protocol = "HTTP"

  deregistration_delay = var.deregistration_delay_s

  health_check {
    enabled             = true
    path                = var.health_check_path
    timeout             = var.health_check_timeout
    interval            = var.health_check_interval
    healthy_threshold   = 5
    unhealthy_threshold = 2
  }
}

// Linear deployments start the new tasks in whichever target group is idle.
resource "aws_lb_target_group" "alternate" {
  count = var.linear_deployment == null ? 0 : 1

  name        = "${var.name}-alternate"
  vpc_id      = var.cluster_config.vpc_id
  target_type = "ip"

  port     = var.http_port
  protocol = "HTTP"

  deregistration_delay = var.deregistration_delay_s

  health_check {
    enabled             = true
    path                = var.health_check_path
    timeout             = var.health_check_timeout
    interval            = var.health_check_interval
    healthy_threshold   = 5
    unhealthy_threshold = 2
  }
}

// Lets ECS register targets and change the listener rule weights.
resource "aws_iam_role" "load_balancer" {
  count = var.linear_deployment == null ? 0 : 1

  name = "${var.name}-ecs-load-balancer"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Service = "ecs.amazonaws.com" }
        Action    = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "load_balancer" {
  count = var.linear_deployment == null ? 0 : 1

  role       = aws_iam_role.load_balancer[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonECSInfrastructureRolePolicyForLoadBalancers"
}
