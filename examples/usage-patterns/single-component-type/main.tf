# Single component type - deploy only compute environments.
#
# When only one definition directory is provided the others default to null
# and are skipped entirely. Use this pattern when another team or module owns
# feeders and workflows but you need to stand up shared Batch compute.

module "cirrus_compute_only" {
  source = "../../../"
  # source = "git::https://github.com/Element84/terraform-aws-cirrus-processing.git?ref=vX.Y.Z"

  aws_region = "us-west-2"
  # resource_prefix should generally match cirrus_deployment_name
  resource_prefix        = "cirrus-prod"
  cirrus_deployment_name = "cirrus-prod"

  vpc_subnet_ids            = ["subnet-aaa", "subnet-bbb"]
  vpc_subnet_ids_are_public = false
  vpc_security_group_ids    = ["sg-xxx"]

  # Only compute - feeder and workflow dirs are omitted (null by default)
  compute_definitions_dir = "${path.module}/cirrus/compute"

  # Template variable structure is flexible - organize it however your YAML
  # ${...} references expect. Per-definition keys are a recommended convention.
  compute_definitions_variables = {
    fargate-basic = {
      max_vcpus = 256
    }
  }
}
