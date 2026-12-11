terraform {
  required_version = "~> 1"

  required_providers {
    aws = {
      source                = "hashicorp/aws"
      version               = "~> 6.21"
      configuration_aliases = [aws.us-east-1]
    }
    fastly = {
      source  = "fastly/fastly"
      version = "~> 10.5"
    }
  }
}
