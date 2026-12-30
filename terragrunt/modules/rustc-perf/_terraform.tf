// Configuration for Terraform itself.

terraform {
  required_providers {
    aws = {
      source                = "hashicorp/aws"
      version               = "~> 5.65"
      configuration_aliases = [aws.us-east-1]
    }
  }
}

data "terraform_remote_state" "shared" {
  backend = "s3"
  config = {
    profile = "legacy"
    bucket  = "rust-terraform"
    key     = "simpleinfra/shared.tfstate"
    region  = "us-west-1"
  }
}
