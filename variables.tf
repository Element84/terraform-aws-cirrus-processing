variable "aws_region" {
  description = "AWS region for deployment."
  type        = string
  nullable    = false
}

variable "resource_prefix" {
  description = "String prefix for all named resources."
  type        = string
  nullable    = false
}

variable "cirrus_deployment_name" {
  description = "Cirrus deployment name for SSM parameter lookups."
  type        = string
  nullable    = false
}

variable "vpc_subnet_ids" {
  description = "List of Subnet IDs where any Batch compute resources and VPC-enabled Lambdas will be deployed."
  type        = list(string)
  nullable    = true
  default     = null
}

variable "vpc_subnet_ids_are_public" {
  description = <<-DESCRIPTION
    Flag indicating if the provided subnets are public.
    This flag does not make them public or private; it is on you to provide the correct value.
  DESCRIPTION
  type        = bool
  nullable    = true
  default     = null
}

variable "vpc_security_group_ids" {
  description = <<-DESCRIPTION
    List of Security Group IDs applied to any Batch compute resources and VPC-enabled Lambdas.
  DESCRIPTION
  type        = list(string)
  nullable    = true
  default     = null
}

variable "compute_definitions_dir" {
  description = <<-DESC
    Relative path from root module to directory containing compute definition.yaml files.
    The module will recursively search for all definition.yaml files within this directory.
    Set to null to skip compute environment creation.
  DESC
  type        = string
  nullable    = true
  default     = null
}

variable "compute_definitions_variables" {
  description = <<-DESC
    Variables for templating compute definition.yaml files.

    The structure is flexible. Common patterns include:
      - Using "shared" for cross-compute values (convention, not reserved)
      - Namespaces matching compute environment names
      - Any nested structure you prefer

    Example:
      compute_definitions_variables = {
        shared = {                    # Convention for cross-compute vars
          max_vcpus = "256"
        }
        compute-alpha = {             # Per-compute namespace
          instance_types = ["m5.large"]
        }
        ...
      }

    How to access variables in templates:
      - $${builtin.CIRRUS_PAYLOAD_BUCKET}  : System-provided Cirrus SSM parameters
      - $${shared.instance_types}          : Your variables from the "shared" key above
      - $${compute-alpha.max_vcpus}        : Your variables from any other key you define

    Reserved top-level keys (cannot be used):
      - builtin
  DESC
  type        = any
  default     = {}

  validation {
    condition = alltrue([
      !contains(keys(var.compute_definitions_variables), "builtin")
    ])
    error_message = "Key 'builtin' is reserved and cannot be used as a compute environment name."
  }
}

variable "workflow_definitions_dir" {
  description = <<-DESC
    Relative path from root module to directory containing workflow definition.yaml files.
    The module will recursively search for all definition.yaml files within this directory.
    Set to null to skip workflow creation.
  DESC
  type        = string
  nullable    = true
  default     = null
}

variable "workflow_definitions_variables" {
  description = <<-DESC
    Variables for templating workflow definition.yaml and state machine JSON files.

    The structure is flexible and up to you. Common patterns include:
      - Using "shared" for cross-workflow values (convention, not reserved)
      - Namespaces matching workflow names
      - Nested structures like workflow.task for granular control
      - Any custom organization that suits your needs

    Example:
      workflow_definitions_variables = {
        shared = {                      # Convention for cross-workflow vars
          api-url = "https://api.example.com"
        }
        my-workflow = {
          image-tag = "v1.0"            # Per-workflow vars
          preprocess = {                # Nested task-specific vars
            timeout = 300
          }
        }
      }

    How to access variables in templates:
      - $${builtin.CIRRUS_PAYLOAD_BUCKET}      : System-provided Cirrus SSM parameters
      - $${tasks.my-task.lambda.function_arn}  : System-provided task outputs (state machine only)
      - $${shared.api-url}                     : Your variables from the "shared" key above
      - $${my-workflow.image-tag}              : Your variables from any other key you define
      - $${my-workflow.preprocess.timeout}     : Nested values work too

    Reserved top-level keys (cannot be used):
      - builtin
      - tasks
  DESC
  type        = any
  default     = {}

  validation {
    condition = alltrue([
      !contains(keys(var.workflow_definitions_variables), "builtin"),
      !contains(keys(var.workflow_definitions_variables), "tasks"),
    ])
    error_message = "Keys 'builtin' and 'tasks' are reserved and cannot be used as workflow names."
  }
}

variable "feeder_definitions_dir" {
  description = <<-DESC
    Relative path from root module to directory containing feeder definition.yaml files.
    The module will recursively search for all definition.yaml files within this directory.
    Set to null to skip feeder creation.
  DESC
  type        = string
  nullable    = true
  default     = null
}

variable "feeder_definitions_variables" {
  description = <<-DESC
    Variables for templating feeder definition.yaml files.

    The structure is flexible and up to you. Common patterns include:
      - Using "shared" for cross-feeder values (convention, not reserved)
      - Namespaces matching feeder names
      - Any nested structure you prefer

    Example:
      feeder_definitions_variables = {
        shared = {                      # Convention for cross-feeder vars
          ecr_registry = "123456789.dkr.ecr.us-west-2.amazonaws.com"
        }
        my-feeder = {                   # Per-feeder namespace
          image_tag = "v1.0"
        }
      }

    How to access variables in templates:
      - $${builtin.CIRRUS_PAYLOAD_BUCKET}  : System-provided Cirrus SSM parameters
      - $${shared.ecr_registry}            : Your variables from the "shared" key above
      - $${my-feeder.image_tag}            : Your variables from any other key you define

    Reserved top-level keys (cannot be used):
      - builtin
  DESC
  type        = any
  default     = {}

  validation {
    condition = alltrue([
      !contains(keys(var.feeder_definitions_variables), "builtin")
    ])
    error_message = "Key 'builtin' is reserved and cannot be used as a feeder name."
  }
}

variable "common_tags" {
  description = <<-DESC
    Optional common tags to apply to taggable resources (Lambda functions,
    Batch resources, SQS queues, IAM roles, state machines, etc.).
    These will be merged with Cirrus-specific tags.

    Example:
    common_tags = {
      project = "earth-observation"
      owner   = "data-team"
    }
  DESC
  type        = map(string)
  default     = {}
}
