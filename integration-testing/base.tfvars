# =============================================================================
# BASE CONFIGURATION - Shared across mock-infra and all tests
# =============================================================================
# This file contains infrastructure configuration that is shared between
# mock-infra and base-infra (tests).
# =============================================================================

# AWS/Infrastructure
aws_region = "us-west-2"

# Cirrus deployment metadata
resource_prefix        = "cptf-ci"
cirrus_deployment_name = "cptf-ci"
project_name           = "cptf"
environment            = "ci"

cirrus_inputs = {
  cirrus_data_bucket     = ""
  cirrus_payload_bucket  = ""
  cirrus_log_level       = "DEBUG"
  deploy_alarms          = false
  warning_sns_topic_arn  = null
  critical_sns_topic_arn = null

  # No API
  api_settings = null

  cirrus_process_lambda_timeout                             = 10
  cirrus_process_lambda_memory                              = 512
  cirrus_process_lambda_reserved_concurrency                = 16
  cirrus_process_sqs_timeout                                = 180
  cirrus_process_sqs_max_receive_count                      = 5
  cirrus_update_state_lambda_timeout                        = 15
  cirrus_update_state_lambda_memory                         = 512
  cirrus_pre_batch_lambda_timeout                           = 15
  cirrus_pre_batch_lambda_memory                            = 512
  cirrus_post_batch_lambda_timeout                          = 15
  cirrus_post_batch_lambda_memory                           = 512
  cirrus_timestream_magnetic_store_retention_period_in_days = 93
  cirrus_timestream_memory_store_retention_period_in_hours  = 24

  cirrus_lambda_version   = "1.3.2"
  cirrus_lambda_pyversion = "3.13"
}
