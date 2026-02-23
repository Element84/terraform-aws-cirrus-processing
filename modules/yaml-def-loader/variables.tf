# =============================================================================
# YAML DEFINITION LOADER MODULE - VARIABLES
# =============================================================================
# Reusable module for loading and templating YAML definition files.
# Handles name extraction, variable namespacing, and validation.
# =============================================================================

variable "cirrus_params" {
  description = <<-DESC
    Map of Cirrus deployment parameters from SSM.
    These parameters are made available as builtin variables during YAML templating.

    The module does not directly reference specific keys; it passes all parameters
    through to the YAML templates. Common keys include:
      - CIRRUS_PREFIX
      - CIRRUS_PAYLOAD_BUCKET
      - CIRRUS_DATA_BUCKET
      - CIRRUS_PROCESS_QUEUE_URL
      - CIRRUS_PROCESS_QUEUE_ARN
      - CIRRUS_WORKFLOW_EVENT_TOPIC_ARN
      - CIRRUS_PUBLISH_TOPIC_ARN
      - CIRRUS_LOG_LEVEL
      - CIRRUS_STATE_DB
      - CIRRUS_PRE_BATCH_LAMBDA_ARN
      - CIRRUS_POST_BATCH_LAMBDA_ARN
      ...
  DESC
  type        = map(string)
  nullable    = false
}

variable "definitions_dir" {
  description = <<-DESC
    Relative path from the root module to the directory containing definition.yaml files.
    The module will recursively search for all definition.yaml files within this directory.
    Set to null or empty string to skip loading (returns empty map).
  DESC
  type        = string
  default     = null
}

variable "definitions_variables" {
  description = <<-DESC
    User-defined variables for templating definition files.

    Structure is flexible and up to you. Common patterns:
      - "shared" for cross-definition values (convention, not reserved)
      - Namespaces matching definition names
      - Any nested structure you prefer

    Example:
      definitions_variables = {
        shared = {
          api-url = "https://api.example.com"  # Cross-definition vars
        }
        my-definition = {
          image-tag = "v1.0"                   # Per-definition vars
        }
      }

    The 'builtin' namespace is automatically populated from cirrus_params.
  DESC
  type        = any
  default     = {}
}
