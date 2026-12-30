locals {
  domain_name = "docs.rs"
}

module "certificate" {
  source = "../shared/modules/acm-certificate"

  providers = {
    aws = aws.east1
  }

  domains = [
    local.domain_name,
  ]
}

data "aws_route53_zone" "webapp" {
  // Convert foo.bar.baz into bar.baz
  name = join(".", reverse(slice(reverse(split(".", local.domain_name)), 0, 2)))
}
