terraform {
  required_version = ">= 1.13.0"

  # S3 parameters (bucket, key, region) are passed at runtime via
  # -backend-config flags in run-test.sh
  backend "s3" {
    use_lockfile = true
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}
