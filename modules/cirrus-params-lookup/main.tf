# =============================================================================
# CIRRUS DEPLOYMENT PARAMETERS
# =============================================================================
# Query SSM parameters for a Cirrus deployment.
# Parameter names match SSM paths (without prefix) in uppercase.
# =============================================================================

locals {
  parameter_prefix = "/deployment/${var.deployment_name}/"

  # List of all Cirrus parameters to query
  parameter_names = toset([
    "CIRRUS_PAYLOAD_BUCKET",
    "CIRRUS_DATA_BUCKET",
    "CIRRUS_PUBLISH_TOPIC_ARN",
    "CIRRUS_PROCESS_QUEUE_URL",
    "CIRRUS_PROCESS_QUEUE_ARN",
    "CIRRUS_WORKFLOW_EVENT_TOPIC_ARN",
    "CIRRUS_LOG_LEVEL",
    "CIRRUS_STATE_DB",
    "CIRRUS_PREFIX",
    "CIRRUS_PRE_BATCH_LAMBDA_ARN",
    "CIRRUS_POST_BATCH_LAMBDA_ARN",
  ])
}

data "aws_ssm_parameter" "cirrus" {
  for_each = local.parameter_names

  name = "${local.parameter_prefix}${each.key}"
}
