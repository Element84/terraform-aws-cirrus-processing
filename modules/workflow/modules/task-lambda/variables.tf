variable "resource_prefix" {
  description = "String prefix for all named resources."
  type        = string
  nullable    = false
}

variable "vpc_subnet_ids" {
  description = "Subnet IDs for VPC-enabled Lambdas. Required if `task_config.lambda.vpc_enabled` is true."
  type        = list(string)
  nullable    = false
  default     = []

  validation {
    condition     = var.task_config.lambda.vpc_enabled ? length(var.vpc_subnet_ids) > 0 : true
    error_message = "VPC-enabled Lambdas require at least one subnet ID."
  }
}

# This is a soft barrier to avoid confusing errors; the variable isn't used beyond here.
# tflint-ignore: terraform_unused_declarations
variable "vpc_subnet_ids_are_public" {
  description = <<-DESCRIPTION
    Whether the provided subnets are public.
    Must be false if `task_config.lambda.vpc_enabled` is true.
  DESCRIPTION
  type        = bool
  nullable    = true
  default     = null

  validation {
    condition     = length(var.vpc_subnet_ids) > 0 ? var.vpc_subnet_ids_are_public != null : true
    error_message = "You must specify whether the provided subnets are public or private."
  }

  validation {
    condition     = var.task_config.lambda.vpc_enabled ? !var.vpc_subnet_ids_are_public : true
    error_message = "VPC-enabled Lambdas must use private subnets (public subnets lack Lambda-compatible internet egress)."
  }
}

variable "vpc_security_group_ids" {
  description = "Security Group IDs for VPC-enabled Lambdas. Required if `task_config.lambda.vpc_enabled` is true."
  type        = list(string)
  nullable    = false
  default     = []

  validation {
    condition     = var.task_config.lambda.vpc_enabled ? length(var.vpc_security_group_ids) > 0 : true
    error_message = "VPC-enabled Lambdas require at least one security group ID."
  }
}

variable "workflow_name" {
  description = "Name of the parent workflow."
  type        = string
  nullable    = false
}

variable "task_config" {
  description = <<-DESCRIPTION
  Configuration for the Lambda task.

  `name`: Identifier for the task. Valid characters: [A-Za-z0-9-]

  `role_statements`: Optional list of additional IAM policy statements for the Lambda role.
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

  `lambda`: Lambda function configuration (required).
  - `vpc_enabled`: Deploy in VPC (default: false)
  - `description`: Function description (optional)
  - `ecr_image_uri`: ECR image URI for container-based Lambda (optional)
  - `resolve_ecr_tag_to_digest`: Force updates when mutable tag changes (default: false)
  - `filename`: Local ZIP file path, relative to root module (optional)
  - `s3_bucket`: S3 bucket containing the deployment package (optional)
  - `s3_key`: S3 key of the deployment package (optional)
  - `handler`: Function handler, for ZIP packages (optional)
  - `runtime`: Lambda runtime, for ZIP packages (optional)
  - `timeout_seconds`: Function timeout in seconds (default: 900)
  - `memory_mb`: Memory allocation in MB (default: 128)
  - `ephemeral_storage_mb`: /tmp storage in MB (default: 512)
  - `architectures`: CPU architectures, e.g. ["x86_64"] or ["arm64"] (default: ["x86_64"])
  - `env_vars`: Map of environment variables (default: {})
  - `publish`: Publish versions (default: false)
  - `provisioned_concurrent_executions`: Number of instances to keep warm (optional, WARNING: significant cost implications)
  - `reserved_concurrent_executions`: Maximum concurrent executions, -1 for unreserved (default: -1)
  - `alias_name`: Alias name for provisioned concurrency (default: "provisioned")
  - `image_config`: Optional container image overrides
    - `command`: Override CMD for the container (optional)
    - `entry_point`: Override ENTRYPOINT for the container (optional)
    - `working_directory`: Override working directory (optional)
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
    })), [])

    lambda = object({
      vpc_enabled               = optional(bool, false)
      description               = optional(string)
      ecr_image_uri             = optional(string)
      resolve_ecr_tag_to_digest = optional(bool, false)
      filename                  = optional(string)
      s3_bucket                 = optional(string)
      s3_key                    = optional(string)
      handler                   = optional(string)
      runtime                   = optional(string)
      timeout_seconds           = optional(number, 900)
      memory_mb                 = optional(number, 128)
      ephemeral_storage_mb      = optional(number, 512)
      architectures             = optional(list(string), ["x86_64"])
      env_vars                  = optional(map(string), {})
      publish                   = optional(bool, false)

      # Concurrency configuration
      provisioned_concurrent_executions = optional(number)
      reserved_concurrent_executions    = optional(number, -1)
      alias_name                        = optional(string, "provisioned")

      image_config = optional(object({
        command           = optional(list(string))
        entry_point       = optional(list(string))
        working_directory = optional(string)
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

  validation {
    condition = (
      var.task_config.lambda.provisioned_concurrent_executions == null ||
      var.task_config.lambda.provisioned_concurrent_executions > 0
    )
    error_message = "provisioned_concurrent_executions must be greater than 0 if specified."
  }

  validation {
    condition = (
      var.task_config.lambda.provisioned_concurrent_executions == null ||
      var.task_config.lambda.publish != false
    )
    error_message = "provisioned_concurrent_executions requires publish to be true."
  }
}

variable "common_tags" {
  description = "Common tags to apply to taggable resources (Lambda function, IAM role)."
  type        = map(string)
  default     = {}
}
