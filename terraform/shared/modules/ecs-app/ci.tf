// ECR repository which will store the Docker image powering the application.

module "ecr" {
  source = "../ecr-repo"
  name   = var.name
}

// Terraform needs this provider to clear the two deleted GitHub Actions
// secrets from state on the next apply.
module "iam_ci" {
  source = "../gha-iam-user"
  org    = split("/", var.repo)[0]
}
