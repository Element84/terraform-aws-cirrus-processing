variable "resource_prefix" {
  description = "String prefix for all named resources."
  type        = string
  nullable    = false
}

variable "vpc_subnet_ids" {
  description = "Subnet IDs for VPC-enabled Lambdas. Required if `feeder_config.lambda.vpc_enabled` is true."
  type        = list(string)
  nullable    = false
  default     = []

  validation {
    condition     = var.feeder_config.lambda.vpc_enabled ? length(var.vpc_subnet_ids) > 0 : true
    error_message = "VPC-enabled Lambdas require at least one subnet ID."
  }
}

# This is a soft barrier to avoid confusing errors; the variable isn't used beyond here.
# tflint-ignore: terraform_unused_declarations
variable "vpc_subnet_ids_are_public" {
  description = <<-DESCRIPTION
    Whether the provided subnets are public.
    Must be false if `feeder_config.lambda.vpc_enabled` is true."
  DESCRIPTION
  type        = bool
  nullable    = true
  default     = null

  validation {
    condition     = length(var.vpc_subnet_ids) > 0 ? var.vpc_subnet_ids_are_public != null : true
    error_message = "You must specify whether the provided subnets are public or private."
  }

  validation {
    condition     = var.feeder_config.lambda.vpc_enabled ? !var.vpc_subnet_ids_are_public : true
    error_message = "VPC-enabled Lambdas must use private subnets (public subnets lack Lambda-compatible internet egress)."
  }
}

variable "vpc_security_group_ids" {
  description = "Security Group IDs for VPC-enabled Lambdas. Required if `feeder_config.lambda.vpc_enabled` is true."
  type        = list(string)
  nullable    = false
  default     = []

  validation {
    condition     = var.feeder_config.lambda.vpc_enabled ? length(var.vpc_security_group_ids) > 0 : true
    error_message = "VPC-enabled Lambdas require at least one security group ID."
  }
}

variable "feeder_config" {
  description = <<-DESCRIPTION
  Feeder configuration.

  `name`: Unique identifier for this feeder. Valid characters: [A-Za-z0-9-]
  `role_statements`: Additional IAM policy statements for the Lambda role

  `lambda`: Lambda function configuration (required)
    - `vpc_enabled`: Deploy in VPC
    - `ecr_image_uri`: ECR image URI for container-based Lambda
    - `resolve_ecr_tag_to_digest`: Force updates when mutable tag changes
    - `filename`: Local ZIP file path (relative to root module)
    - `s3_bucket` + `s3_key`: S3-hosted ZIP file
    - `handler`: Function handler (for ZIP packages)
    - `runtime`: Lambda runtime (for ZIP packages)
    - `timeout_seconds`: Function timeout (default: 30)
    - `memory_mb`: Memory allocation in MB (default: 128)
    - `ephemeral_storage_mb`: /tmp storage in MB (default: 512)
    - `architectures`: CPU architectures (default: ["x86_64"])
    - `env_vars`: Environment variables
    - `image_config`: Container image overrides
    - `description`: Function description
    - `publish`: Publish versions
    - `provisioned_concurrent_executions`: Number of instances to keep warm (WARNING: significant cost implications)
    - `reserved_concurrent_executions`: Maximum concurrent executions (-1 for unreserved)
    - `alias_name`: Alias name for provisioned concurrency (default: "provisioned")

  `sqs`: Optional SQS queue configuration
    - `delay_seconds`, `max_message_size`, `message_retention_seconds`
    - `receive_wait_time_seconds`, `visibility_timeout_seconds`
    - `max_receive_count`: Messages before DLQ (default: 5)

  `triggers`: Event sources for the feeder
    - `s3`: List of S3 bucket notification configurations
    - `sns`: List of SNS topic subscription configurations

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
      # Network - required
      vpc_enabled = bool

      # Code source (one of these required)
      ecr_image_uri             = optional(string)
      resolve_ecr_tag_to_digest = optional(bool, false)
      filename                  = optional(string)
      s3_bucket                 = optional(string)
      s3_key                    = optional(string)

      # Runtime configuration
      handler              = optional(string)
      runtime              = optional(string)
      timeout_seconds      = optional(number, 30)
      memory_mb            = optional(number, 128)
      ephemeral_storage_mb = optional(number, 512)
      architectures        = optional(list(string), ["x86_64"])
      publish              = optional(bool, false)

      # Concurrency configuration
      provisioned_concurrent_executions = optional(number)
      reserved_concurrent_executions    = optional(number, -1)
      alias_name                        = optional(string, "provisioned")

      # Environment
      env_vars = optional(map(string), {})

      # Container image config
      image_config = optional(object({
        command           = optional(list(string))
        entry_point       = optional(list(string))
        working_directory = optional(string)
      }))

      # Metadata
      description = optional(string)
    })

    sqs = optional(object({
      delay_seconds              = optional(number)
      max_message_size           = optional(number)
      message_retention_seconds  = optional(number)
      receive_wait_time_seconds  = optional(number)
      visibility_timeout_seconds = optional(number)
      max_receive_count          = optional(number, 5)
    }))

    triggers = optional(object({
      s3 = optional(list(object({
        bucket_name   = string
        bucket_arn    = string
        events        = list(string)
        filter_prefix = optional(string)
        filter_suffix = optional(string)
      })), [])

      sns = optional(list(object({
        topic_arn            = string
        delivery_policy      = optional(string)
        filter_policy        = optional(string)
        filter_policy_scope  = optional(string)
        raw_message_delivery = optional(bool)
      })), [])
    }))
  })

  nullable = false

  validation {
    condition = (
      var.feeder_config.lambda.provisioned_concurrent_executions == null ||
      var.feeder_config.lambda.provisioned_concurrent_executions > 0
    )
    error_message = "provisioned_concurrent_executions must be greater than 0 if specified."
  }

  validation {
    condition = (
      var.feeder_config.lambda.provisioned_concurrent_executions == null ||
      var.feeder_config.lambda.publish != false
    )
    error_message = "provisioned_concurrent_executions requires publish to be true (or unset). Remove 'publish = false' from your configuration."
  }
}

variable "process_queue" {
  description = "Process queue URL and ARN for feeder output."
  type = object({
    url = string
    arn = string
  })
  nullable = false
}

variable "common_tags" {
  description = "Common tags to apply to taggable resources (Lambda function, SQS queues, IAM role)."
  type        = map(string)
  default     = {}
}
