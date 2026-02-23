# =============================================================================
# TEST SUITE DEPENDENCIES
# =============================================================================
# Load remote state from test infrastructure and merge values into shared
# variables for compute, feeder, and workflow definitions.
#
# User-provided values in test.tfvars always take precedence.
# =============================================================================

# Remote state for test infrastructure dependencies (mock-infra)
data "terraform_remote_state" "test_dependencies" {
  backend = "s3"

  config = {
    bucket = var.state_bucket
    key    = "${var.state_key_prefix}/mock-infra/terraform.tfstate"
    region = var.state_region
  }
}

# =============================================================================
# VPC DATA (auto-discovery fallback)
# =============================================================================
# Provides VPC, subnet, and security group values when not explicitly set.
# Explicit variable values always take precedence over auto-discovered values.

module "vpc_data" {
  source             = "../vpc-data"
  use_public_subnets = var.testing__use_public_subnet
}

locals {
  # Resolve VPC values: explicit vars take precedence, otherwise auto-discover
  resolved_vpc_subnet_ids            = var.vpc_subnet_ids != null ? var.vpc_subnet_ids : module.vpc_data.subnet_ids
  resolved_vpc_subnet_ids_are_public = var.vpc_subnet_ids != null ? var.vpc_subnet_ids_are_public : module.vpc_data.subnets_are_public
  resolved_vpc_security_group_ids    = var.vpc_security_group_ids != null ? var.vpc_security_group_ids : [module.vpc_data.security_group_id]

  # Base shared variables from test dependencies
  test_shared_base = {
    # Docker images - workflow variable names
    ecr_registry                   = try(data.terraform_remote_state.test_dependencies.outputs.docker_images.wait.registry, "")
    wait_stac_task_ecr_repo        = try(data.terraform_remote_state.test_dependencies.outputs.docker_images.wait.repository, "")
    wait_stac_task_image_tag       = try(data.terraform_remote_state.test_dependencies.outputs.docker_images.wait.tag, "")
    wait_stac_task_image_tag_arm64 = try(data.terraform_remote_state.test_dependencies.outputs.docker_images.wait_arm64.tag, "")

    # Lambda zips - feeder variable names
    feeder_s3_bucket = try(data.terraform_remote_state.test_dependencies.outputs.lambda_zips.feeder_basic.s3_bucket, "")
    feeder_s3_key    = try(data.terraform_remote_state.test_dependencies.outputs.lambda_zips.feeder_basic.s3_key, "")
    feeder_handler   = try(data.terraform_remote_state.test_dependencies.outputs.lambda_zips.feeder_basic.handler, "")
    feeder_runtime   = try(data.terraform_remote_state.test_dependencies.outputs.lambda_zips.feeder_basic.runtime, "")

    # Cirrus process queue (from Cirrus module in dependencies)
    # This will eventually be added as an SSM parameter in the upstream, but not yet
    process_queue_url = try(data.terraform_remote_state.test_dependencies.outputs.cirrus_process_queue.url, "")
    process_queue_arn = try(data.terraform_remote_state.test_dependencies.outputs.cirrus_process_queue.arn, "")

    # S3 trigger bucket (from dependencies module)
    s3_trigger_bucket = try(data.terraform_remote_state.test_dependencies.outputs.s3_trigger.bucket_name, "")
    s3_trigger_arn    = try(data.terraform_remote_state.test_dependencies.outputs.s3_trigger.bucket_arn, "")

    # SNS trigger topic (from dependencies module)
    sns_trigger_topic = try(data.terraform_remote_state.test_dependencies.outputs.sns_trigger.topic_name, "")
    sns_trigger_arn   = try(data.terraform_remote_state.test_dependencies.outputs.sns_trigger.topic_arn, "")

    # Test execution roles (for execution_role_arn override tests)
    test_exec_role_1_arn = try(data.terraform_remote_state.test_dependencies.outputs.test_execution_roles.role_1.arn, "")
    test_exec_role_2_arn = try(data.terraform_remote_state.test_dependencies.outputs.test_execution_roles.role_2.arn, "")

    # Test launch template (for EC2 launch template tests)
    test_launch_template_id   = try(data.terraform_remote_state.test_dependencies.outputs.test_launch_template.id, "")
    test_launch_template_name = try(data.terraform_remote_state.test_dependencies.outputs.test_launch_template.name, "")
  }

  # Merge with user-provided variables (user values take precedence)
  compute_definitions_variables_merged = merge(
    var.compute_definitions_variables,
    {
      shared = merge(
        local.test_shared_base,
        try(var.compute_definitions_variables.shared, {})
      )
    }
  )

  feeder_definitions_variables_merged = merge(
    var.feeder_definitions_variables,
    {
      shared = merge(
        local.test_shared_base,
        try(var.feeder_definitions_variables.shared, {})
      )
    }
  )

  workflow_definitions_variables_merged = merge(
    var.workflow_definitions_variables,
    {
      shared = merge(
        local.test_shared_base,
        try(var.workflow_definitions_variables.shared, {})
      )
    }
  )

  # Translate paths from base-infra-relative to root-module-relative
  # Test paths are specified relative to base-infra (e.g., "../tests/0000-smoke-tests/compute")
  # Root module needs paths relative to workspace root (e.g., "integration-testing/tests/0000-smoke-tests/compute")
  # We use path.module to get the absolute path, then make it relative to path.root
  compute_definitions_dir_translated = var.compute_definitions_dir != null ? (
    trimsuffix(trimprefix("${path.module}/${var.compute_definitions_dir}", "${path.root}/"), "/")
  ) : null

  workflow_definitions_dir_translated = var.workflow_definitions_dir != null ? (
    trimsuffix(trimprefix("${path.module}/${var.workflow_definitions_dir}", "${path.root}/"), "/")
  ) : null

  feeder_definitions_dir_translated = var.feeder_definitions_dir != null ? (
    trimsuffix(trimprefix("${path.module}/${var.feeder_definitions_dir}", "${path.root}/"), "/")
  ) : null
}

# =============================================================================
# ROOT MODULE
# =============================================================================
# Use the actual root module with test-specific merged variables

module "root" {
  source = "../.."

  # Core infrastructure settings
  aws_region                = var.aws_region
  resource_prefix           = var.resource_prefix
  cirrus_deployment_name    = var.cirrus_deployment_name
  vpc_subnet_ids            = local.resolved_vpc_subnet_ids
  vpc_subnet_ids_are_public = local.resolved_vpc_subnet_ids_are_public
  vpc_security_group_ids    = local.resolved_vpc_security_group_ids

  # Definition directories (translated to be relative to root module)
  compute_definitions_dir  = local.compute_definitions_dir_translated
  workflow_definitions_dir = local.workflow_definitions_dir_translated
  feeder_definitions_dir   = local.feeder_definitions_dir_translated

  # Merged variables with test dependencies injected
  compute_definitions_variables  = local.compute_definitions_variables_merged
  workflow_definitions_variables = local.workflow_definitions_variables_merged
  feeder_definitions_variables   = local.feeder_definitions_variables_merged
}
