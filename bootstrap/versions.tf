# OpenTofu settings for bootstrap. There is no backend block, so this stack's
# state stays on the laptop. It cannot use the S3 bucket, because it is the
# stack that creates the bucket.
terraform {
  required_version = ">= 1.10"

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
