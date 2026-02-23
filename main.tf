# =============================================================================
# CIRRUS DEPLOYMENT PARAMETERS
# =============================================================================

module "cirrus_params_lookup" {
  source = "./modules/cirrus-params-lookup"

  deployment_name = var.cirrus_deployment_name
}

# =============================================================================
# FEEDERS
# =============================================================================

module "feeder_definitions" {
  source = "./modules/yaml-def-loader"

  # Load and convert deeply nested definition.yaml's (if any) into HCL
  definitions_dir       = var.feeder_definitions_dir
  definitions_variables = var.feeder_definitions_variables

  # Cirrus deployment parameters for template use
  cirrus_params = module.cirrus_params_lookup.cirrus_params
}

locals {
  # Process queue from Cirrus params
  process_queue = {
    url = module.cirrus_params_lookup.cirrus_params["CIRRUS_PROCESS_QUEUE_URL"]
    arn = module.cirrus_params_lookup.cirrus_params["CIRRUS_PROCESS_QUEUE_ARN"]
  }
}

module "feeder" {
  source   = "./modules/feeder"
  for_each = module.feeder_definitions.as_hcl

  resource_prefix           = var.resource_prefix
  vpc_subnet_ids            = var.vpc_subnet_ids
  vpc_subnet_ids_are_public = var.vpc_subnet_ids_are_public
  vpc_security_group_ids    = var.vpc_security_group_ids

  feeder_config = each.value
  process_queue = local.process_queue
  common_tags   = var.common_tags
}


# =============================================================================
# COMPUTE ENVIRONMENTS
# =============================================================================

module "compute_definitions" {
  source = "./modules/yaml-def-loader"

  # Load and convert deeply nested definition.yaml's (if any) into HCL
  definitions_dir       = var.compute_definitions_dir
  definitions_variables = var.compute_definitions_variables

  # Cirrus deployment parameters for template use
  cirrus_params = module.cirrus_params_lookup.cirrus_params
}

module "compute" {
  source   = "./modules/compute"
  for_each = module.compute_definitions.as_hcl

  resource_prefix           = var.resource_prefix
  vpc_subnet_ids            = var.vpc_subnet_ids
  vpc_subnet_ids_are_public = var.vpc_subnet_ids_are_public
  vpc_security_group_ids    = var.vpc_security_group_ids

  compute_config = each.value
  common_tags    = var.common_tags
}


# =============================================================================
# WORKFLOWS
# =============================================================================

module "workflow_definitions" {
  source = "./modules/yaml-def-loader"

  # Load and convert deeply nested definition.yaml's (if any) into HCL
  definitions_dir       = var.workflow_definitions_dir
  definitions_variables = var.workflow_definitions_variables

  # Cirrus deployment parameters for template use
  cirrus_params = module.cirrus_params_lookup.cirrus_params
}

module "workflow" {
  source   = "./modules/workflow"
  for_each = module.workflow_definitions.as_hcl

  resource_prefix           = var.resource_prefix
  vpc_subnet_ids            = var.vpc_subnet_ids
  vpc_subnet_ids_are_public = var.vpc_subnet_ids_are_public
  vpc_security_group_ids    = var.vpc_security_group_ids

  workflow_config    = each.value
  cirrus_params      = module.cirrus_params_lookup.cirrus_params
  state_machine_vars = var.workflow_definitions_variables
  workflow_compute = {
    for name, compute_module in module.compute :
    name => compute_module.compute
  }
  common_tags = var.common_tags
}
