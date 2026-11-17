terraform {
  required_version = ">= 1.10"

  backend "s3" {
    bucket       = "richspokes-tofu-state-k7q2"
    key          = "infra/terraform.tfstate"
    region       = "eu-north-1"
    use_lockfile = true
  }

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
