// Configuration for Terraform itself.

terraform {
  required_version = "~> 1"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.27"
    }
    fastly = {
      source  = "fastly/fastly"
      version = "~> 10.5"
    }
  }
}

# Only used for the public `fastly_ip_ranges` data source.
provider "fastly" {
  no_auth = true
}
