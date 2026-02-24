data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  current_account = data.aws_caller_identity.current.account_id
  current_region  = data.aws_region.current.id

  function_name = "${var.resource_prefix}-${var.workflow_name}-${var.task_config.name}"

  # IAM role name: prefix + workflow + task + region, with hash if > 64 chars
  # IAM is global, so region ensures multi-region uniqueness
  lambda_role_full_name = "${var.resource_prefix}-${var.workflow_name}-${var.task_config.name}-${local.current_region}"
  lambda_role_name = (
    length(local.lambda_role_full_name) <= 64
    ? local.lambda_role_full_name
    : "${substr(local.lambda_role_full_name, 0, 55)}-${substr(md5(local.lambda_role_full_name), 0, 8)}"
  )

  # Determine if using container image
  is_container_image = var.task_config.lambda.ecr_image_uri != null

  # Concurrency configuration
  has_provisioned_concurrency = var.task_config.lambda.provisioned_concurrent_executions != null
  effective_publish           = local.has_provisioned_concurrency ? true : var.task_config.lambda.publish

  # Tags for all task resources
  task_base_tags = merge(
    var.common_tags, # Already includes workflow-name from parent
    {
      "cirrus:task-name" = var.task_config.name
    }
  )
}


# =============================================================================
# S3 OBJECT METADATA (for S3-hosted zip files)
# =============================================================================

# Fetch S3 object metadata to get etag for source_code_hash
data "aws_s3_object" "lambda_code" {
  count = !local.is_container_image && var.task_config.lambda.s3_bucket != null ? 1 : 0

  bucket = var.task_config.lambda.s3_bucket
  key    = var.task_config.lambda.s3_key
}

# =============================================================================
# ECR IMAGE DIGEST RESOLUTION (optional)
# =============================================================================

# Parse ECR image URI to extract repository and tag
locals {
  ecr_image_parts = local.is_container_image ? regex(
    "^([0-9]+\\.dkr\\.ecr\\.[a-z0-9-]+\\.amazonaws\\.com/[^:@]+):?([^@]*)@?(.*)$",
    var.task_config.lambda.ecr_image_uri
  ) : ["", "", ""]

  ecr_repository_url = local.ecr_image_parts[0]
  ecr_image_tag      = local.ecr_image_parts[1] != "" ? local.ecr_image_parts[1] : "latest"
  ecr_image_digest   = local.ecr_image_parts[2]

  # Only resolve if requested and tag provided (not digest)
  should_resolve_digest = (
    local.is_container_image &&
    var.task_config.lambda.resolve_ecr_tag_to_digest &&
    local.ecr_image_digest == ""
  )

  # Extract repository name from URL for data source
  ecr_repository_name = local.is_container_image ? regex(
    "^[0-9]+\\.dkr\\.ecr\\.[a-z0-9-]+\\.amazonaws\\.com/(.+)$",
    local.ecr_repository_url
  )[0] : ""
}

data "aws_ecr_image" "this" {
  count = local.should_resolve_digest ? 1 : 0

  repository_name = local.ecr_repository_name
  image_tag       = local.ecr_image_tag
}

locals {
  # Final image URI
  final_image_uri = local.is_container_image ? (
    local.should_resolve_digest
    ? "${local.ecr_repository_url}@${data.aws_ecr_image.this[0].image_digest}"
    : var.task_config.lambda.ecr_image_uri
  ) : null
}


# =============================================================================
# IAM ROLE
# =============================================================================

data "aws_iam_policy_document" "assume_role" {
  statement {
    sid     = "LambdaServiceAssumeRole"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.current_account]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = local.lambda_role_name
  description        = "Lambda execution role for ${local.function_name}"
  assume_role_policy = data.aws_iam_policy_document.assume_role.json
  tags               = local.task_base_tags
}

# Basic Lambda execution (CloudWatch Logs)
resource "aws_iam_role_policy_attachment" "basic_execution" {
  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# VPC access (if enabled)
resource "aws_iam_role_policy_attachment" "vpc_access" {
  count = var.task_config.lambda.vpc_enabled ? 1 : 0

  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}


# =============================================================================
# IAM POLICY - CUSTOM STATEMENTS
# =============================================================================

data "aws_iam_policy_document" "custom" {
  count = try(length(var.task_config.role_statements), 0) > 0 ? 1 : 0

  dynamic "statement" {
    for_each = var.task_config.role_statements
    content {
      sid           = statement.value.sid
      effect        = statement.value.effect
      actions       = statement.value.actions
      resources     = statement.value.resources
      not_actions   = statement.value.not_actions
      not_resources = statement.value.not_resources

      dynamic "condition" {
        for_each = coalesce(statement.value.conditions, [])
        content {
          test     = condition.value.test
          variable = condition.value.variable
          values   = condition.value.values
        }
      }
    }
  }
}

resource "aws_iam_role_policy" "custom" {
  count = try(length(var.task_config.role_statements), 0) > 0 ? 1 : 0

  name   = "${local.function_name}-custom"
  role   = aws_iam_role.this.name
  policy = data.aws_iam_policy_document.custom[0].json
}


# =============================================================================
# LAMBDA FUNCTION
# =============================================================================

#trivy:ignore:AVD-AWS-0066 -- Lambda tracing not currently implemented
resource "aws_lambda_function" "this" {
  function_name = local.function_name
  description   = var.task_config.lambda.description
  role          = aws_iam_role.this.arn

  # Container image configuration
  package_type = local.is_container_image ? "Image" : "Zip"
  image_uri    = local.final_image_uri

  # Zip file configuration
  filename = !local.is_container_image && var.task_config.lambda.filename != null ? "${path.root}/${var.task_config.lambda.filename}" : null
  handler  = !local.is_container_image ? var.task_config.lambda.handler : null
  runtime  = !local.is_container_image ? var.task_config.lambda.runtime : null

  # S3-hosted zip
  s3_bucket = var.task_config.lambda.s3_bucket
  s3_key    = var.task_config.lambda.s3_key

  # Trigger updates on source changes
  source_code_hash = (
    var.task_config.lambda.filename != null
    ? filebase64sha256("${path.root}/${var.task_config.lambda.filename}")
    : length(data.aws_s3_object.lambda_code) > 0
    ? data.aws_s3_object.lambda_code[0].etag
    : local.should_resolve_digest
    ? base64sha256(data.aws_ecr_image.this[0].image_digest)
    : null
  )

  timeout       = var.task_config.lambda.timeout_seconds
  memory_size   = var.task_config.lambda.memory_mb
  architectures = var.task_config.lambda.architectures
  publish       = local.effective_publish

  # Reserved concurrency (set to null if -1)
  reserved_concurrent_executions = (
    var.task_config.lambda.reserved_concurrent_executions != -1
    ? var.task_config.lambda.reserved_concurrent_executions
    : null
  )

  ephemeral_storage {
    size = var.task_config.lambda.ephemeral_storage_mb
  }

  dynamic "image_config" {
    for_each = local.is_container_image && var.task_config.lambda.image_config != null ? [var.task_config.lambda.image_config] : []
    content {
      command           = image_config.value.command
      entry_point       = image_config.value.entry_point
      working_directory = image_config.value.working_directory
    }
  }

  dynamic "vpc_config" {
    for_each = var.task_config.lambda.vpc_enabled ? [1] : []
    content {
      subnet_ids         = var.vpc_subnet_ids
      security_group_ids = var.vpc_security_group_ids
    }
  }

  environment {
    variables = var.task_config.lambda.env_vars
  }

  tags = local.task_base_tags

  depends_on = [
    aws_iam_role_policy_attachment.basic_execution,
    aws_iam_role_policy_attachment.vpc_access,
    aws_iam_role_policy.custom,
  ]
}

# =============================================================================
# LAMBDA ALIAS (for provisioned concurrency)
# =============================================================================

resource "aws_lambda_alias" "provisioned" {
  count = local.has_provisioned_concurrency ? 1 : 0

  name             = var.task_config.lambda.alias_name
  description      = "Alias for ${local.function_name} with provisioned concurrency"
  function_name    = aws_lambda_function.this.function_name
  function_version = aws_lambda_function.this.version
}

# =============================================================================
# PROVISIONED CONCURRENCY
# =============================================================================

resource "aws_lambda_provisioned_concurrency_config" "this" {
  count = local.has_provisioned_concurrency ? 1 : 0

  function_name                     = aws_lambda_function.this.function_name
  qualifier                         = aws_lambda_alias.provisioned[0].name
  provisioned_concurrent_executions = var.task_config.lambda.provisioned_concurrent_executions

  depends_on = [aws_lambda_alias.provisioned]
}
