# Single component instance - deploy exactly one workflow.
#
# The workflow definitions directory contains a single subdirectory with one
# definition.yaml (and its state-machine.json). This is the simplest way to
# ship a standalone workflow that references an existing Cirrus deployment's
# compute and core infrastructure.
#
# Directory layout:
#   cirrus/workflows/
#     my-workflow/
#       definition.yaml
#       state-machine.json

module "cirrus_single_workflow" {
  source = "../../../"
  # source = "git::https://github.com/Element84/terraform-aws-cirrus-processing.git?ref=vX.Y.Z"

  aws_region = "us-west-2"
  # resource_prefix should generally match cirrus_deployment_name
  resource_prefix        = "cirrus-prod"
  cirrus_deployment_name = "cirrus-prod"

  # Only workflows - no feeders or compute
  workflow_definitions_dir = "${path.module}/cirrus/workflows"

  # Template variable structure is flexible - the "shared" key and
  # per-definition keys are a recommended convention, not a requirement.
  # Structure these however your YAML ${...} references expect.
  workflow_definitions_variables = {
    shared = {
      ecr_image_base = "123456789012.dkr.ecr.us-west-2.amazonaws.com/workflows"
    }
    my-workflow = {
      image_tag = "v1.0.0"
      process-task = {
        timeout_seconds = 120
        memory_mb       = 512
      }
    }
  }
}
