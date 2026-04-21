# Multi-region - deploy identical compute and workflows to two regions.
#
# Two module invocations share the same definition directories and template
# variables but target different AWS regions via aliased providers. This is
# useful for active-active or disaster-recovery topologies.
#
# NOTE: These invocations can be split across two separate repos (or root
# modules) if you want independent Terraform state for each region.

provider "aws" {
  alias  = "us_west"
  region = "us-west-2"
}

provider "aws" {
  alias  = "us_east"
  region = "us-east-1"
}

# Shared template variables - defined once, reused by both invocations.
# The map structure is flexible; the "shared" key and per-definition keys
# are a recommended convention, not a requirement.
locals {
  compute_vars = {
    fargate-basic = {
      max_vcpus = 256
    }
  }

  workflow_vars = {
    shared = {
      ecr_image_base = "123456789012.dkr.ecr.us-west-2.amazonaws.com/workflows"
    }
    publish-workflow = {
      image_tag = "v1.0.0"
      process-task = {
        timeout_seconds = 300
        memory_mb       = 1024
      }
    }
  }
}

# --- US-West-2 ---------------------------------------------------------------

module "cirrus_us_west" {
  source = "../../../"
  # source = "git::https://github.com/Element84/terraform-aws-cirrus-processing.git?ref=vX.Y.Z"

  providers = { aws = aws.us_west }

  aws_region = "us-west-2"
  # resource_prefix should generally match cirrus_deployment_name
  resource_prefix        = "cirrus-prod"
  cirrus_deployment_name = "cirrus-prod"

  vpc_subnet_ids            = ["subnet-west-aaa", "subnet-west-bbb"]
  vpc_subnet_ids_are_public = false
  vpc_security_group_ids    = ["sg-west-xxx"]

  # Same definitions, same variables - different region
  compute_definitions_dir  = "${path.module}/cirrus/compute"
  workflow_definitions_dir = "${path.module}/cirrus/workflows"

  compute_definitions_variables  = local.compute_vars
  workflow_definitions_variables = local.workflow_vars
}

# --- US-East-1 ---------------------------------------------------------------

module "cirrus_us_east" {
  source = "../../../"
  # source = "git::https://github.com/Element84/terraform-aws-cirrus-processing.git?ref=vX.Y.Z"

  providers = { aws = aws.us_east }

  aws_region = "us-east-1"
  # resource_prefix should generally match cirrus_deployment_name
  resource_prefix        = "cirrus-prod"
  cirrus_deployment_name = "cirrus-prod"

  vpc_subnet_ids            = ["subnet-east-aaa", "subnet-east-bbb"]
  vpc_subnet_ids_are_public = false
  vpc_security_group_ids    = ["sg-east-xxx"]

  # Same definitions, same variables - different region
  compute_definitions_dir  = "${path.module}/cirrus/compute"
  workflow_definitions_dir = "${path.module}/cirrus/workflows"

  compute_definitions_variables  = local.compute_vars
  workflow_definitions_variables = local.workflow_vars
}
