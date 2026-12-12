module "aws_eu_central_1" {
  source = "./aws-region"
  providers = {
    aws = aws.eu-central-1
  }

  instances = {
    "dev-desktop-staging" = {
      instance_type = "t3a.small"
      instance_arch = "amd64"
      storage       = 1000
    }
    "dev-desktop-eu-1" = {
      instance_type = "c9g.8xlarge"
      instance_arch = "arm64"
      storage       = 6000
    }
  }
}

module "aws_us_east_1" {
  source = "./aws-region"
  providers = {
    aws = aws.us-east-1
  }

  instances = {
    "dev-desktop-us-1" = {
      instance_type = "c9g.12xlarge"
      instance_arch = "arm64"
      storage       = 6000
    }
  }
}
