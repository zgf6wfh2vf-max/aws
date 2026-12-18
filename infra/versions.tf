# OpenTofu settings for the infra stack: which versions to use and where to
# keep the state.
terraform {
  required_version = ">= 1.10"

  # State is kept in the S3 bucket created by bootstrap. Each stack has its
  # own key, so the infra stack cannot overwrite another stack's state.
  # use_lockfile writes a lock file next to the state, so two runs cannot
  # change it at the same time.
  backend "s3" {
    bucket       = "richspokes-tofu-state-k7q2"
    key          = "infra/terraform.tfstate"
    region       = "eu-north-1"
    use_lockfile = true
  }

  # Any 6.x version of the AWS provider. The exact version is recorded in
  # .terraform.lock.hcl.
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "eu-north-1"
}
