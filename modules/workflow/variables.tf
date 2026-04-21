variable "resource_prefix" {
  description = "String prefix for all named resources."
  type        = string
  nullable    = false
}

variable "vpc_subnet_ids" {
  description = "Subnet IDs for VPC-enabled Lambdas. Not applicable to Batch jobs; those use their compute environment's networking."
  type        = list(string)
  default     = null
}

variable "vpc_subnet_ids_are_public" {
  description = "Whether the provided subnets are public. Not applicable to Batch jobs; those use their compute environment's networking."
  type        = bool
  default     = null
}

variable "vpc_security_group_ids" {
  description = "Security group IDs for VPC-enabled Lambdas. Not applicable to Batch jobs; those use their compute environment's networking."
  type        = list(string)
  default     = null
}

variable "workflow_compute" {
  description = <<-DESC
    Map of compute module outputs, keyed by a user-defined name.
    Batch tasks reference these by key via `batch.compute_name`.
  DESC
  type = map(object({
    job_queue_arn = string
    is_fargate    = bool
    is_public     = bool
  }))
  default = {}
}

variable "cirrus_params" {
  description = <<-DESC
    Map of Cirrus deployment parameters from SSM.
    These parameters are merged under the 'builtin' namespace for state machine templating.

    Common keys include:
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

variable "state_machine_vars" {
  description = <<-DESC
    Variables to be used in state machine templating.

    Structure is flexible - organize however works for your use case.

    Example: {
      shared = { api-url = "..." }         # Convention for cross-workflow vars
      my-workflow = {
        queue-url = "..."                  # Per-workflow vars
        preprocess = { timeout = 300 }     # Optional nested task vars
      }
    }

    The 'builtin' namespace is automatically populated from cirrus_params.
    Reserved top-level keys: builtin, tasks
  DESC
  type        = any
  default     = {}
}

variable "workflow_config" {
  description = <<-DESCRIPTION
  Complete workflow definition including tasks and state machine.

  `name`: Identifier for the workflow. Must be unique per regional cirrus deployment.

  `publish`: Whether to publish a version of the state machine (default: false).

  `state_machine_filepath`: Path to the ASL (Amazon States Language) JSON file for the state machine.

  `role_statements`: Optional list of additional IAM policy statements for the state machine execution role.
  - `sid`: Statement ID (required)
  - `effect`: Allow or Deny (required)
  - `actions`: List of allowed actions (optional, mutually exclusive with `not_actions`)
  - `resources`: List of resource ARNs (optional, mutually exclusive with `not_resources`)
  - `not_actions`: List of excluded actions (optional)
  - `not_resources`: List of excluded resource ARNs (optional)
  - `conditions`: Optional list of IAM conditions
    - `test`: Condition operator, e.g. StringEquals (required)
    - `variable`: Condition key (required)
    - `values`: List of condition values (required)

  `tasks`: Optional list of task definitions (default: []).
  - `name`: Identifier for the task (required)
  - `type`: Task type, one of "lambda" or "batch" (required)
  - `role_statements`: Optional list of additional IAM policy statements for the task role
    - (same structure as workflow-level `role_statements` above)
  - `lambda`: Lambda function configuration (required when type is "lambda")
    - `vpc_enabled`: Deploy in VPC (required)
    - `description`: Function description (optional)
    - `ecr_image_uri`: ECR image URI for container-based Lambda (optional)
    - `resolve_ecr_tag_to_digest`: Force updates when mutable tag changes (optional)
    - `filename`: Local ZIP file path, relative to root module (optional)
    - `s3_bucket`: S3 bucket containing the deployment package (optional)
    - `s3_key`: S3 key of the deployment package (optional)
    - `handler`: Function handler, for ZIP packages (optional)
    - `runtime`: Lambda runtime, for ZIP packages (optional)
    - `timeout_seconds`: Function timeout in seconds (optional)
    - `memory_mb`: Memory allocation in MB (optional)
    - `ephemeral_storage_mb`: /tmp storage in MB (optional)
    - `architectures`: CPU architectures, e.g. ["x86_64"] or ["arm64"] (optional)
    - `env_vars`: Map of environment variables (optional)
    - `publish`: Publish versions (optional)
    - `image_config`: Optional container image overrides
      - `command`: Override CMD for the container (optional)
      - `entry_point`: Override ENTRYPOINT for the container (optional)
      - `working_directory`: Override working directory (optional)
  - `batch`: Batch job definition configuration (required when type is "batch")
    - `compute_name`: Key into the `workflow_compute` map (required)
    - `execution_role_arn`: Override execution role ARN (optional; Fargate: auto-created if null, EC2: uses instance profile if null)
    - `container_properties`: JSON string for container configuration (required)
    - `resolve_ecr_tag_to_digest`: Force updates when mutable tag changes (optional)
    - `timeout_seconds`: Job timeout in seconds (optional)
    - `scheduling_priority`: Priority for fair share scheduling (optional)
    - `share_identifier`: Share identifier for fair share scheduling (optional)
    - `parameters`: Map of default parameter values (optional, values must not be empty strings)
    - `retry_strategy`: Optional retry configuration
      - `attempts`: Number of retry attempts (required)
      - `evaluate_on_exit`: Optional list of exit-condition evaluations
        - `action`: Action to take, e.g. RETRY or EXIT (required)
        - `on_exit_code`: Exit code pattern to match (optional)
        - `on_reason`: Reason pattern to match (optional)
        - `on_status_reason`: Status reason pattern to match (optional)
  DESCRIPTION
  type = object({
    name = string

    publish = optional(bool, false)

    state_machine_filepath = string

    role_statements = optional(list(object({
      sid           = string
      effect        = string
      actions       = optional(list(string))
      resources     = optional(list(string))
      not_actions   = optional(list(string))
      not_resources = optional(list(string))
      conditions = optional(list(object({
        test     = string
        variable = string
        values   = list(string)
      })))
    })))

    tasks = optional(list(object({
      name = string
      type = string # "lambda" | "batch"

      role_statements = optional(list(object({
        sid           = string
        effect        = string
        actions       = optional(list(string))
        resources     = optional(list(string))
        not_actions   = optional(list(string))
        not_resources = optional(list(string))
        conditions = optional(list(object({
          test     = string
          variable = string
          values   = list(string)
        })))
      })))

      lambda = optional(object({
        vpc_enabled               = bool
        description               = optional(string)
        ecr_image_uri             = optional(string)
        resolve_ecr_tag_to_digest = optional(bool)
        filename                  = optional(string)
        s3_bucket                 = optional(string)
        s3_key                    = optional(string)
        handler                   = optional(string)
        runtime                   = optional(string)
        timeout_seconds           = optional(number)
        memory_mb                 = optional(number)
        ephemeral_storage_mb      = optional(number)
        architectures             = optional(list(string))
        env_vars                  = optional(map(string))
        publish                   = optional(bool)
        image_config = optional(object({
          command           = optional(list(string))
          entry_point       = optional(list(string))
          working_directory = optional(string)
        }))
      }))

      batch = optional(object({
        compute_name              = string           # Key into var.workflow_compute
        execution_role_arn        = optional(string) # Override execution role (Fargate: auto-created if null, EC2: uses instance profile if null)
        container_properties      = string           # JSON
        resolve_ecr_tag_to_digest = optional(bool)
        timeout_seconds           = optional(number)
        scheduling_priority       = optional(number)
        share_identifier          = optional(string)
        parameters                = optional(map(string))
        retry_strategy = optional(object({
          attempts = number
          evaluate_on_exit = optional(list(object({
            action           = string
            on_exit_code     = optional(string)
            on_reason        = optional(string)
            on_status_reason = optional(string)
          })))
        }))
      }))
    })), [])
  })
  nullable = false

  validation {
    condition = alltrue([
      for t in coalesce(var.workflow_config.tasks, []) : contains(["lambda", "batch"], t.type)
    ])
    error_message = "Task type must be 'lambda' or 'batch'."
  }

  validation {
    condition = alltrue([
      for t in coalesce(var.workflow_config.tasks, []) : t.lambda != null if t.type == "lambda"
    ])
    error_message = "Lambda tasks must have a 'lambda' configuration block."
  }

  validation {
    condition = alltrue([
      for t in coalesce(var.workflow_config.tasks, []) : t.batch != null if t.type == "batch"
    ])
    error_message = "Batch tasks must have a 'batch' configuration block."
  }

  validation {
    condition     = length(coalesce(var.workflow_config.tasks, [])) == length(distinct([for t in coalesce(var.workflow_config.tasks, []) : t.name]))
    error_message = "Task names must be unique within the workflow."
  }

  validation {
    condition = alltrue([
      for s in coalesce(var.workflow_config.role_statements, []) :
      (s.actions != null || s.not_actions != null) &&
      (s.resources != null || s.not_resources != null)
    ])
    error_message = "Each workflow role statement must have either 'actions' or 'not_actions', and either 'resources' or 'not_resources'."
  }

  validation {
    condition = alltrue(flatten([
      for t in coalesce(var.workflow_config.tasks, []) : [
        for s in coalesce(t.role_statements, []) :
        (s.actions != null || s.not_actions != null) &&
        (s.resources != null || s.not_resources != null)
      ]
    ]))
    error_message = "Each task role statement must have either 'actions' or 'not_actions', and either 'resources' or 'not_resources'."
  }

  validation {
    condition = alltrue(flatten([
      for task in var.workflow_config.tasks : [
        for param_key, param_val in coalesce(try(task.batch.parameters, {}), {}) :
        param_val != ""
      ]
    ]))
    error_message = <<-ERROR
      Batch Job Definition 'parameters' key/val pairs must not have empty string
      values; doing so will result in Terraform creating new definition versions
      during every deploy. Use a filler string value instead. These values are
      replaced at job submission time.
    ERROR
  }
}

variable "common_tags" {
  description = "Common tags to apply to taggable resources (state machine, IAM roles)."
  type        = map(string)
  default     = {}
}
