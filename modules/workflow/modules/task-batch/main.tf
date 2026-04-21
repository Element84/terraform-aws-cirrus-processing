data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  current_account = data.aws_caller_identity.current.account_id
  current_region  = data.aws_region.current.id

  job_definition_name = "${var.resource_prefix}-${var.workflow_name}-${var.task_config.name}"

  # IAM role names: prefix + workflow + task + region, with hash if > 64 chars
  # IAM is global, so region ensures multi-region uniqueness
  batch_role_full_name = "${var.resource_prefix}-${var.workflow_name}-${var.task_config.name}-${local.current_region}"
  batch_role_name = (
    length(local.batch_role_full_name) <= 64
    ? local.batch_role_full_name
    : "${substr(local.batch_role_full_name, 0, 55)}-${substr(md5(local.batch_role_full_name), 0, 8)}"
  )

  execution_role_full_name = "${var.resource_prefix}-${var.workflow_name}-${var.task_config.name}-exec-${local.current_region}"
  execution_role_name = (
    length(local.execution_role_full_name) <= 64
    ? local.execution_role_full_name
    : "${substr(local.execution_role_full_name, 0, 55)}-${substr(md5(local.execution_role_full_name), 0, 8)}"
  )

  # Execution role creation: auto-create if Fargate and none provided
  create_execution_role = var.is_fargate && var.execution_role_arn == null

  # Final execution role ARN to use
  # For EC2: null (uses instance profile)
  # For Fargate: user-provided or auto-created
  final_execution_role_arn = (
    var.execution_role_arn != null
    ? var.execution_role_arn
    : (local.create_execution_role ? aws_iam_role.execution[0].arn : null)
  )

  # Parse container properties to extract image for digest resolution
  container_props = jsondecode(var.task_config.batch.container_properties)
  original_image  = local.container_props.image

  # Tags for all task resources
  task_base_tags = merge(
    var.common_tags, # Already includes workflow-name from parent
    {
      "cirrus:task-name" = var.task_config.name
    }
  )
}


# =============================================================================
# ECR IMAGE DIGEST RESOLUTION (optional)
# =============================================================================

locals {
  # Check if image looks like an ECR image with a tag
  is_ecr_image = can(regex("^[0-9]+\\.dkr\\.ecr\\.[a-z0-9-]+\\.amazonaws\\.com/", local.original_image))

  ecr_image_parts = local.is_ecr_image ? regex(
    "^([0-9]+\\.dkr\\.ecr\\.[a-z0-9-]+\\.amazonaws\\.com/[^:@]+):?([^@]*)@?(.*)$",
    local.original_image
  ) : ["", "", ""]

  ecr_repository_url = local.ecr_image_parts[0]
  ecr_image_tag      = local.ecr_image_parts[1] != "" ? local.ecr_image_parts[1] : "latest"
  ecr_image_digest   = local.ecr_image_parts[2]

  # Only resolve if requested, ECR image, and tag provided (not digest)
  should_resolve_digest = (
    local.is_ecr_image &&
    var.task_config.batch.resolve_ecr_tag_to_digest &&
    local.ecr_image_digest == ""
  )

  # Extract repository name from URL for data source
  ecr_repository_name = local.is_ecr_image ? regex(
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
  final_image = local.should_resolve_digest ? "${local.ecr_repository_url}@${data.aws_ecr_image.this[0].image_digest}" : local.original_image

  # Rebuild container properties with resolved image and job role
  base_merged_props = merge(
    local.container_props,
    {
      image      = local.final_image
      jobRoleArn = aws_iam_role.job.arn
    }
  )

  # For Fargate, add executionRoleArn and networkConfiguration
  fargate_additions = {
    executionRoleArn = local.final_execution_role_arn
    networkConfiguration = {
      # Only applicable for Fargate, not EC2
      assignPublicIp = var.is_public ? "ENABLED" : "DISABLED"
    }
  }

  # Use merge with conditional spread - jsonencode will handle the final result
  final_container_props = var.is_fargate ? jsonencode(merge(
    local.base_merged_props,
    local.fargate_additions
  )) : jsonencode(local.base_merged_props)
}


# =============================================================================
# IAM ROLE - ECS TASK EXECUTION (for Fargate infrastructure)
# =============================================================================

data "aws_iam_policy_document" "execution_assume_role" {
  count = local.create_execution_role ? 1 : 0

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.current_account]
    }
  }
}

resource "aws_iam_role" "execution" {
  count = local.create_execution_role ? 1 : 0

  name               = local.execution_role_name
  description        = "ECS task execution role for Batch task '${var.workflow_name}/${var.task_config.name}'"
  assume_role_policy = data.aws_iam_policy_document.execution_assume_role[0].json
  tags               = local.task_base_tags
}

resource "aws_iam_role_policy_attachment" "execution" {
  count = local.create_execution_role ? 1 : 0

  role       = aws_iam_role.execution[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}


# =============================================================================
# IAM ROLE - BATCH JOB
# =============================================================================

data "aws_iam_policy_document" "assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.current_account]
    }
  }
}

resource "aws_iam_role" "job" {
  name               = local.batch_role_name
  description        = "Batch job role for ${local.job_definition_name}"
  assume_role_policy = data.aws_iam_policy_document.assume_role.json
  tags               = local.task_base_tags
}


# =============================================================================
# IAM POLICY - CIRRUS PAYLOAD BUCKET (auto-injected)
# =============================================================================

data "aws_iam_policy_document" "cirrus_payload_bucket" {
  statement {
    sid    = "AllowCirrusPayloadBucketList"
    effect = "Allow"
    actions = [
      "s3:GetBucketLocation",
      "s3:ListBucket"
    ]
    resources = [
      "arn:aws:s3:::${var.payload_bucket}"
    ]
  }

  statement {
    sid    = "AllowCirrusPayloadBucketReadWrite"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject"
    ]
    resources = [
      "arn:aws:s3:::${var.payload_bucket}/*"
    ]
  }
}

resource "aws_iam_role_policy" "cirrus_payload_bucket" {
  name_prefix = "${var.workflow_name}-${var.task_config.name}-payload-"
  role        = aws_iam_role.job.name
  policy      = data.aws_iam_policy_document.cirrus_payload_bucket.json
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

  name_prefix = "${var.workflow_name}-${var.task_config.name}-custom-"
  role        = aws_iam_role.job.name
  policy      = data.aws_iam_policy_document.custom[0].json
}


# =============================================================================
# BATCH JOB DEFINITION
# =============================================================================

resource "aws_batch_job_definition" "this" {
  name = local.job_definition_name
  type = "container"

  platform_capabilities = var.is_fargate ? ["FARGATE"] : ["EC2"]

  container_properties = local.final_container_props

  scheduling_priority = var.task_config.batch.scheduling_priority
  parameters          = var.task_config.batch.parameters

  dynamic "timeout" {
    for_each = var.task_config.batch.timeout_seconds != null ? [1] : []
    content {
      attempt_duration_seconds = var.task_config.batch.timeout_seconds
    }
  }

  dynamic "retry_strategy" {
    for_each = var.task_config.batch.retry_strategy != null ? [var.task_config.batch.retry_strategy] : []
    content {
      attempts = retry_strategy.value.attempts

      dynamic "evaluate_on_exit" {
        for_each = coalesce(retry_strategy.value.evaluate_on_exit, [])
        content {
          action           = evaluate_on_exit.value.action
          on_exit_code     = evaluate_on_exit.value.on_exit_code
          on_reason        = evaluate_on_exit.value.on_reason
          on_status_reason = evaluate_on_exit.value.on_status_reason
        }
      }
    }
  }

  propagate_tags = true
  tags           = local.task_base_tags

  depends_on = [
    aws_iam_role_policy.cirrus_payload_bucket,
    aws_iam_role_policy.custom,
  ]
}
