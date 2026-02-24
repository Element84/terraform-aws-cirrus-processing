# Private and public subnets - split compute across network tiers.
#
# Two module invocations share the same compute definitions but target
# different subnets. The public invocation is suited for workloads that
# need direct internet access (e.g., pulling from external registries),
# while the private invocation is for internal-only processing behind a
# NAT gateway.
#
# NOTE: These invocations can be split across two separate repos (or root
# modules) if you want independent Terraform state for each subnet tier.

# --- Public subnets ----------------------------------------------------------

module "cirrus_compute_public" {
  source = "../../../"
  # source = "git::https://github.com/Element84/terraform-aws-cirrus-processing.git?ref=vX.Y.Z"

  aws_region = "us-west-2"
  # resource_prefix should generally match cirrus_deployment_name
  resource_prefix        = "cirrus-prod"
  cirrus_deployment_name = "cirrus-prod"

  # Public subnets - Fargate tasks get public IPs and can reach the internet
  # directly without a NAT gateway.
  vpc_subnet_ids            = ["subnet-pub-aaa", "subnet-pub-bbb"]
  vpc_subnet_ids_are_public = true
  vpc_security_group_ids    = ["sg-public"]

  compute_definitions_dir = "${path.module}/cirrus/compute"

  # Template variable structure is flexible - organize it however your YAML
  # ${...} references expect.
  compute_definitions_variables = {
    fargate-basic = {
      max_vcpus = 128
    }
  }
}

# --- Private subnets ---------------------------------------------------------

module "cirrus_compute_private" {
  source = "../../../"
  # source = "git::https://github.com/Element84/terraform-aws-cirrus-processing.git?ref=vX.Y.Z"

  aws_region = "us-west-2"
  # resource_prefix should generally match cirrus_deployment_name
  resource_prefix        = "cirrus-prod"
  cirrus_deployment_name = "cirrus-prod"

  # Private subnets - outbound traffic routes through a NAT gateway.
  # Batch compute environments will NOT assign public IPs.
  vpc_subnet_ids            = ["subnet-priv-aaa", "subnet-priv-bbb"]
  vpc_subnet_ids_are_public = false
  vpc_security_group_ids    = ["sg-private"]

  compute_definitions_dir = "${path.module}/cirrus/compute"

  compute_definitions_variables = {
    fargate-basic = {
      max_vcpus = 512
    }
  }
}
