variable "resource_prefix" {
  description = "String prefix for all named resources."
  type        = string
  nullable    = false
}

variable "workflow_name" {
  description = "Name of the parent workflow."
  type        = string
  nullable    = false
}

variable "job_queue_arn" {
  description = "ARN of the Batch job queue."
  type        = string
  nullable    = false
}

variable "execution_role_arn" {
  description = <<-DESC
    Optional ARN of the ECS task execution role.
    - For Fargate: If not provided, one will be auto-created with standard permissions.
    - For EC2: If not provided, the instance profile role will be used.
    - If provided: Will be used for infrastructure operations (ECR pull, CloudWatch logs, etc.)
  DESC
  type        = string
  default     = null
  nullable    = true
}

variable "is_fargate" {
  description = "Whether the compute environment is Fargate-based."
  type        = bool
  nullable    = false
}

variable "is_public" {
  description = "Whether the compute environment is in a public subnet."
  type        = bool
  nullable    = false
}

variable "payload_bucket" {
  description = "Cirrus payload bucket name for automatic S3 permissions."
  type        = string
  nullable    = false
}

variable "task_config" {
  description = <<-DESCRIPTION
  Configuration for the Batch task.

  `name`: Identifier for the task.

  `role_statements`: Optional list of IAM policy statements for the job role.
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

  `batch`: Batch job definition configuration (required).
  - `container_properties`: JSON string for container configuration (required)
  - `resolve_ecr_tag_to_digest`: Resolve mutable ECR tags to immutable digests (default: false)
  - `timeout_seconds`: Job timeout in seconds (optional)
  - `scheduling_priority`: Priority for fair share scheduling (optional)
  - `share_identifier`: Share identifier for fair share scheduling (optional)
  - `parameters`: Map of default parameter values (optional)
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

    batch = object({
      container_properties      = string
      resolve_ecr_tag_to_digest = optional(bool, false)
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
    })
  })

  nullable = false

  validation {
    condition = alltrue([
      for s in coalesce(var.task_config.role_statements, []) :
      (s.actions != null || s.not_actions != null) &&
      (s.resources != null || s.not_resources != null)
    ])
    error_message = "Each role statement must have either 'actions' or 'not_actions', and either 'resources' or 'not_resources'."
  }
}

variable "common_tags" {
  description = "Common tags to apply to taggable resources (Batch job definition, IAM roles)."
  type        = map(string)
  default     = {}
}
