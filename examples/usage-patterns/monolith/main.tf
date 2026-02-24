# Monolith - deploy feeders, compute, and workflows in a single invocation.
#
# Every definition directory is provided and template variables are supplied for
# all component types.

module "cirrus_processing" {
  source = "../../../"
  # source = "git::https://github.com/Element84/terraform-aws-cirrus-processing.git?ref=vX.Y.Z"

  aws_region = "us-west-2"
  # resource_prefix should generally match cirrus_deployment_name
  resource_prefix        = "cirrus-prod"
  cirrus_deployment_name = "cirrus-prod"

  # VPC - all Batch compute and VPC-enabled Lambdas land here
  vpc_subnet_ids            = ["subnet-aaa", "subnet-bbb"]
  vpc_subnet_ids_are_public = false
  vpc_security_group_ids    = ["sg-xxx"]

  # Point at every definition directory
  feeder_definitions_dir   = "${path.module}/cirrus/feeders"
  compute_definitions_dir  = "${path.module}/cirrus/compute"
  workflow_definitions_dir = "${path.module}/cirrus/workflows"

  # --- Template variables ---------------------------------------------------
  # The map structure is flexible - the "shared" key for cross-definition
  # values and per-definition keys matching each YAML `name:` are a
  # recommended convention, not a requirement. Structure these however your
  # YAML ${...} references expect.

  feeder_definitions_variables = {
    shared = {
      ecr_image_base = "123456789012.dkr.ecr.us-west-2.amazonaws.com/feeders"
    }
    my-s3-feeder = {
      image_tag     = "v1.0.0"
      sns_topic_arn = "arn:aws:sns:us-west-2:123456789012:new-imagery"
    }
  }

  compute_definitions_variables = {
    fargate-basic = {
      max_vcpus = 256
    }
    ec2-spot = {
      max_vcpus      = 1024
      bid_percentage = 60
    }
  }

  workflow_definitions_variables = {
    shared = {
      ecr_image_base = "123456789012.dkr.ecr.us-west-2.amazonaws.com/workflows"
    }
    publish-workflow = {
      image_tag = "v2.1.0"
      process-task = {
        timeout_seconds = 300
        memory_mb       = 1024
      }
    }
  }

  common_tags = {
    project     = "earth-observation"
    environment = "production"
    team        = "data-platform"
  }
}
