data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  current_account = data.aws_caller_identity.current.account_id
  current_region  = data.aws_region.current.id

  # Base name for feeder resources
  feeder_name   = "${var.resource_prefix}-${var.feeder_config.name}"
  function_name = local.feeder_name

  # IAM role name: prefix + name + region, with hash if > 64 chars
  # IAM is global, so region ensures multi-region uniqueness
  lambda_role_full_name = "${local.feeder_name}-${local.current_region}"
  lambda_role_name = (
    length(local.lambda_role_full_name) <= 64
    ? local.lambda_role_full_name
    : "${substr(local.lambda_role_full_name, 0, 55)}-${substr(md5(local.lambda_role_full_name), 0, 8)}"
  )

  # Determine if using container image
  is_container_image = var.feeder_config.lambda.ecr_image_uri != null

  # Merge environment variables: user-provided + process queue URL
  lambda_env_vars = merge(
    var.feeder_config.lambda.env_vars,
    { CIRRUS_PROCESS_QUEUE_URL = var.process_queue.url }
  )
  # USE BUILTIN VAR LOOKUP

  # Concurrency configuration
  has_provisioned_concurrency = var.feeder_config.lambda.provisioned_concurrent_executions != null
  effective_publish           = local.has_provisioned_concurrency ? true : var.feeder_config.lambda.publish

  # Tags for all feeder resources
  feeder_base_tags = merge(
    var.common_tags,
    {
      "cirrus:processing-module" = "feeder"
      "cirrus:feeder-name"       = var.feeder_config.name
    }
  )
}


# =============================================================================
# S3 OBJECT METADATA (for S3-hosted zip files)
# =============================================================================

# Fetch S3 object metadata to get etag for source_code_hash
data "aws_s3_object" "lambda_code" {
  count = !local.is_container_image && var.feeder_config.lambda.s3_bucket != null ? 1 : 0

  bucket = var.feeder_config.lambda.s3_bucket
  key    = var.feeder_config.lambda.s3_key
}

# =============================================================================
# ECR IMAGE DIGEST RESOLUTION (optional)
# =============================================================================

# Parse ECR image URI to extract repository and tag
locals {
  ecr_image_parts = local.is_container_image ? regex(
    "^([0-9]+\\.dkr\\.ecr\\.[a-z0-9-]+\\.amazonaws\\.com/[^:@]+):?([^@]*)@?(.*)$",
    var.feeder_config.lambda.ecr_image_uri
  ) : ["", "", ""]

  ecr_repository_url = local.ecr_image_parts[0]
  ecr_image_tag      = local.ecr_image_parts[1] != "" ? local.ecr_image_parts[1] : "latest"
  ecr_image_digest   = local.ecr_image_parts[2]

  # Only resolve if requested and tag provided (not digest)
  should_resolve_digest = (
    local.is_container_image &&
    var.feeder_config.lambda.resolve_ecr_tag_to_digest &&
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
    : var.feeder_config.lambda.ecr_image_uri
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
  tags               = local.feeder_base_tags
}

# Basic Lambda execution (CloudWatch Logs)
resource "aws_iam_role_policy_attachment" "basic_execution" {
  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# VPC access (if enabled)
resource "aws_iam_role_policy_attachment" "vpc_access" {
  count = var.feeder_config.lambda.vpc_enabled ? 1 : 0

  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}


# =============================================================================
# IAM POLICY - SQS PERMISSIONS (feeder-specific)
# =============================================================================

data "aws_iam_policy_document" "sqs_permissions" {
  # Read from feeder queue
  statement {
    sid    = "FeederQueueRead"
    effect = "Allow"
    actions = [
      "sqs:ReceiveMessage",
      "sqs:DeleteMessage",
      "sqs:GetQueueAttributes",
    ]
    resources = [aws_sqs_queue.main.arn]
  }

  # Send to process queue
  statement {
    sid       = "ProcessQueueSend"
    effect    = "Allow"
    actions   = ["sqs:SendMessage"]
    resources = [var.process_queue.arn]
  }
}

resource "aws_iam_role_policy" "sqs_permissions" {
  name   = "${local.function_name}-sqs"
  role   = aws_iam_role.this.name
  policy = data.aws_iam_policy_document.sqs_permissions.json
}


# =============================================================================
# IAM POLICY - CUSTOM STATEMENTS
# =============================================================================

data "aws_iam_policy_document" "custom" {
  count = length(var.feeder_config.role_statements) > 0 ? 1 : 0

  dynamic "statement" {
    for_each = var.feeder_config.role_statements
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
  count = length(var.feeder_config.role_statements) > 0 ? 1 : 0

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
  description   = var.feeder_config.lambda.description
  role          = aws_iam_role.this.arn

  # Container image configuration
  package_type = local.is_container_image ? "Image" : "Zip"
  image_uri    = local.final_image_uri

  # Zip file configuration
  filename = !local.is_container_image && var.feeder_config.lambda.filename != null ? "${path.root}/${var.feeder_config.lambda.filename}" : null
  handler  = !local.is_container_image ? var.feeder_config.lambda.handler : null
  runtime  = !local.is_container_image ? var.feeder_config.lambda.runtime : null

  # S3-hosted zip
  s3_bucket = var.feeder_config.lambda.s3_bucket
  s3_key    = var.feeder_config.lambda.s3_key

  # Trigger updates on source changes
  source_code_hash = (
    var.feeder_config.lambda.filename != null
    ? filebase64sha256("${path.root}/${var.feeder_config.lambda.filename}")
    : length(data.aws_s3_object.lambda_code) > 0
    ? data.aws_s3_object.lambda_code[0].etag
    : local.should_resolve_digest
    ? base64sha256(data.aws_ecr_image.this[0].image_digest)
    : null
  )

  timeout       = var.feeder_config.lambda.timeout_seconds
  memory_size   = var.feeder_config.lambda.memory_mb
  architectures = var.feeder_config.lambda.architectures
  publish       = local.effective_publish

  # Reserved concurrency (set to null if -1)
  reserved_concurrent_executions = (
    var.feeder_config.lambda.reserved_concurrent_executions != -1
    ? var.feeder_config.lambda.reserved_concurrent_executions
    : null
  )

  ephemeral_storage {
    size = var.feeder_config.lambda.ephemeral_storage_mb
  }

  dynamic "image_config" {
    for_each = local.is_container_image && var.feeder_config.lambda.image_config != null ? [var.feeder_config.lambda.image_config] : []
    content {
      command           = image_config.value.command
      entry_point       = image_config.value.entry_point
      working_directory = image_config.value.working_directory
    }
  }

  dynamic "vpc_config" {
    for_each = var.feeder_config.lambda.vpc_enabled ? [1] : []
    content {
      subnet_ids         = var.vpc_subnet_ids
      security_group_ids = var.vpc_security_group_ids
    }
  }

  environment {
    variables = local.lambda_env_vars
  }

  tags = local.feeder_base_tags

  depends_on = [
    aws_iam_role_policy_attachment.basic_execution,
    aws_iam_role_policy_attachment.vpc_access,
    aws_iam_role_policy.sqs_permissions,
    aws_iam_role_policy.custom,
  ]
}

# =============================================================================
# LAMBDA ALIAS (for provisioned concurrency)
# =============================================================================

resource "aws_lambda_alias" "provisioned" {
  count = local.has_provisioned_concurrency ? 1 : 0

  name             = var.feeder_config.lambda.alias_name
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
  provisioned_concurrent_executions = var.feeder_config.lambda.provisioned_concurrent_executions

  depends_on = [aws_lambda_alias.provisioned]
}


# =============================================================================
# SQS QUEUE (main)
# =============================================================================

locals {
  # Check if any triggers are configured
  has_s3_triggers  = try(length(var.feeder_config.triggers.s3), 0) > 0
  has_sns_triggers = try(length(var.feeder_config.triggers.sns), 0) > 0
  has_any_triggers = local.has_s3_triggers || local.has_sns_triggers
}

#trivy:ignore:AVD-AWS-0096 -- SQS encryption not currently implemented
resource "aws_sqs_queue" "main" {
  name = local.feeder_name

  delay_seconds              = try(var.feeder_config.sqs.delay_seconds, null)
  max_message_size           = try(var.feeder_config.sqs.max_message_size, null)
  message_retention_seconds  = try(var.feeder_config.sqs.message_retention_seconds, null)
  receive_wait_time_seconds  = try(var.feeder_config.sqs.receive_wait_time_seconds, null)
  visibility_timeout_seconds = try(var.feeder_config.sqs.visibility_timeout_seconds, null)

  tags = local.feeder_base_tags
}

resource "aws_sqs_queue_redrive_policy" "main" {
  queue_url = aws_sqs_queue.main.id

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = try(var.feeder_config.sqs.max_receive_count, 5)
  })
}


# =============================================================================
# SQS QUEUE (DLQ)
# =============================================================================

#trivy:ignore:AVD-AWS-0096 -- SQS encryption not currently implemented
resource "aws_sqs_queue" "dlq" {
  name = "${local.feeder_name}-dlq"

  tags = local.feeder_base_tags
}

resource "aws_sqs_queue_redrive_allow_policy" "dlq" {
  queue_url = aws_sqs_queue.dlq.id

  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [aws_sqs_queue.main.arn]
  })
}


# =============================================================================
# SQS QUEUE POLICY (allow S3/SNS to send messages)
# =============================================================================

data "aws_iam_policy_document" "sqs_trigger_access" {
  count = local.has_any_triggers ? 1 : 0

  statement {
    effect    = "Allow"
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.main.arn]

    principals {
      type = "Service"
      identifiers = compact([
        local.has_sns_triggers ? "sns.amazonaws.com" : "",
        local.has_s3_triggers ? "s3.amazonaws.com" : ""
      ])
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values = concat(
        [for t in try(var.feeder_config.triggers.s3, []) : t.bucket_arn],
        [for t in try(var.feeder_config.triggers.sns, []) : t.topic_arn]
      )
    }
  }
}

resource "aws_sqs_queue_policy" "main" {
  count = local.has_any_triggers ? 1 : 0

  queue_url = aws_sqs_queue.main.url
  policy    = data.aws_iam_policy_document.sqs_trigger_access[0].json
}


# =============================================================================
# SQS -> LAMBDA TRIGGER
# =============================================================================

resource "aws_lambda_permission" "sqs" {
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.this.function_name
  principal     = "sqs.amazonaws.com"
  source_arn    = aws_sqs_queue.main.arn
}

resource "aws_lambda_event_source_mapping" "sqs" {
  event_source_arn = aws_sqs_queue.main.arn
  function_name    = local.has_provisioned_concurrency ? aws_lambda_alias.provisioned[0].arn : aws_lambda_function.this.function_name

  depends_on = [aws_lambda_permission.sqs]
}


# =============================================================================
# S3 BUCKET NOTIFICATIONS -> SQS
# =============================================================================
# Note: Each S3 bucket can only have ONE aws_s3_bucket_notification resource.
# If you need multiple feeders to trigger from the same bucket, configure
# the notifications externally and use SNS as an intermediary.
# =============================================================================

resource "aws_s3_bucket_notification" "this" {
  for_each = {
    for trigger in try(var.feeder_config.triggers.s3, []) : trigger.bucket_arn => trigger
  }

  bucket = each.value.bucket_name

  queue {
    queue_arn     = aws_sqs_queue.main.arn
    events        = each.value.events
    filter_prefix = each.value.filter_prefix
    filter_suffix = each.value.filter_suffix
  }

  depends_on = [aws_sqs_queue_policy.main]
}


# =============================================================================
# SNS TOPIC -> SQS
# =============================================================================

resource "aws_sns_topic_subscription" "this" {
  for_each = {
    for trigger in try(var.feeder_config.triggers.sns, []) : trigger.topic_arn => trigger
  }

  topic_arn = each.value.topic_arn
  protocol  = "sqs"
  endpoint  = aws_sqs_queue.main.arn

  delivery_policy      = each.value.delivery_policy != null ? jsonencode(yamldecode(each.value.delivery_policy)) : null
  filter_policy        = each.value.filter_policy != null ? jsonencode(yamldecode(each.value.filter_policy)) : null
  filter_policy_scope  = each.value.filter_policy_scope
  raw_message_delivery = each.value.raw_message_delivery
}
