// Routes perf.rust-lang.org to the ECS service through the load balancer of
// the shared ECS cluster.

locals {
  domain = "perf.rust-lang.org"
}

module "certificate" {
  source = "../acm-certificate"
  legacy = true

  domains = [local.domain]
}

resource "aws_lb_listener_certificate" "service" {
  listener_arn    = local.cluster_config.lb_listener_arn
  certificate_arn = module.certificate.arn
}

resource "aws_lb_listener_rule" "service" {
  listener_arn = local.cluster_config.lb_listener_arn

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.service.arn
  }

  condition {
    host_header {
      values = [local.domain]
    }
  }
}

resource "aws_lb_target_group" "service" {
  name        = "rustc-perf"
  vpc_id      = local.cluster_config.vpc_id
  target_type = "ip"

  port     = 80
  protocol = "HTTP"

  deregistration_delay = 30

  health_check {
    enabled             = true
    path                = "/"
    timeout             = 5
    interval            = 30
    healthy_threshold   = 5
    unhealthy_threshold = 2
  }
}

resource "aws_route53_record" "service" {
  zone_id = data.aws_route53_zone.rust_lang_org.id
  name    = local.domain
  type    = "CNAME"
  ttl     = 300
  records = [local.cluster_config.lb_dns_name]
}
