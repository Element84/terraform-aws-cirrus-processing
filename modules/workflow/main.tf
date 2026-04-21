data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  current_account    = data.aws_caller_identity.current.account_id
  current_region     = data.aws_region.current.id
  state_machine_name = "${var.resource_prefix}-${var.workflow_config.name}"

  # IAM role name: use prefix + workflow + region, with hash suffix if > 64 chars
  # IAM is global, so region ensures multi-region uniqueness
  workflow_role_full_name = "${var.resource_prefix}-${var.workflow_config.name}-${local.current_region}"
  workflow_role_name = (
    length(local.workflow_role_full_name) <= 64
    ? local.workflow_role_full_name
    : "${substr(local.workflow_role_full_name, 0, 55)}-${substr(md5(local.workflow_role_full_name), 0, 8)}"
  )

  # Task type filtering
  lambda_tasks = { for t in var.workflow_config.tasks : t.name => t if t.type == "lambda" }
  batch_tasks  = { for t in var.workflow_config.tasks : t.name => t if t.type == "batch" }

  # Tags for all workflow resources
  workflow_base_tags = merge(
    var.common_tags,
    {
      "cirrus:processing-module" = "workflow"
      "cirrus:workflow-name"     = var.workflow_config.name
    }
  )
}


# =============================================================================
# TASK SUBMODULES
# =============================================================================

module "task_lambda" {
  source   = "./modules/task-lambda"
  for_each = local.lambda_tasks

  resource_prefix           = var.resource_prefix
  workflow_name             = var.workflow_config.name
  vpc_subnet_ids            = var.vpc_subnet_ids
  vpc_subnet_ids_are_public = var.vpc_subnet_ids_are_public
  vpc_security_group_ids    = var.vpc_security_group_ids
  task_config               = each.value
  common_tags               = local.workflow_base_tags
}

module "task_batch" {
  source   = "./modules/task-batch"
  for_each = local.batch_tasks

  resource_prefix    = var.resource_prefix
  workflow_name      = var.workflow_config.name
  job_queue_arn      = var.workflow_compute[each.value.batch.compute_name].job_queue_arn
  execution_role_arn = each.value.batch.execution_role_arn
  is_fargate         = var.workflow_compute[each.value.batch.compute_name].is_fargate
  is_public          = var.workflow_compute[each.value.batch.compute_name].is_public
  payload_bucket     = var.cirrus_params["CIRRUS_PAYLOAD_BUCKET"]
  task_config        = each.value
  common_tags        = local.workflow_base_tags
}


# =============================================================================
# STATE MACHINE TEMPLATING
# =============================================================================

locals {
  # Merge all task outputs for state machine templating
  task_arns = merge(
    {
      for name, t in module.task_lambda : name => {
        lambda = { function_arn = t.function_arn }
        batch  = null
      }
    },
    {
      for name, t in module.task_batch : name => {
        lambda = null
        batch = {
          job_definition_arn = t.job_definition_arn
          job_queue_arn      = t.job_queue_arn
          share_identifier   = t.share_identifier
        }
      }
    }
  )

  # Render the state machine JSON with all variables
  rendered_state_machine = templatefile(
    var.workflow_config.state_machine_filepath,
    merge(
      { tasks = local.task_arns },
      { builtin = var.cirrus_params },
      var.state_machine_vars
    )
  )

  # Minify the JSON (strip whitespace)
  state_machine_json = jsonencode(jsondecode(local.rendered_state_machine))
}


# =============================================================================
# STATE MACHINE IAM - TASK PERMISSIONS
# =============================================================================

locals {
  # Extract builtin task ARNs (pre-batch, post-batch) if they exist
  builtin_task_lambda_arns = compact([
    try(var.cirrus_params["CIRRUS_PRE_BATCH_LAMBDA_ARN"], null),
    try(var.cirrus_params["CIRRUS_POST_BATCH_LAMBDA_ARN"], null),
  ])

  # Build Lambda ARN list directly from known inputs, not regex on unknown state machine
  # This ensures permissions are created at plan time
  # Include both base ARN and :* pattern to support publish=false and publish=true
  workflow_lambda_arns = distinct(concat(
    # Lambda tasks defined in workflow config
    [for name, t in module.task_lambda : t.function_arn],
    [for name, t in module.task_lambda : "${t.function_arn}:*"],
    # Builtin tasks
    local.builtin_task_lambda_arns,
    [for arn in local.builtin_task_lambda_arns : "${arn}:*"],
  ))

  # Batch resources - these ARE unknown at plan time but that's expected
  # The policy will be created, resources filled in at apply time
  # Use arn_prefix (without version) + :* to allow all revisions
  workflow_batch_job_defs = [
    for name, t in module.task_batch : "${t.job_definition_arn_prefix}:*"
  ]
  workflow_batch_queues = distinct([
    for name, t in module.task_batch : t.job_queue_arn
  ])
  workflow_batch_resources = concat(local.workflow_batch_job_defs, local.workflow_batch_queues)

  # Use static task counts from config to determine whether to create policies
  # This avoids count depending on apply-time values from rendered ARNs
  has_lambda_tasks_in_config = length(local.lambda_tasks) > 0 || length(local.builtin_task_lambda_arns) > 0
  has_batch_tasks_in_config  = length(local.batch_tasks) > 0
  has_custom_role_statements = length(coalesce(var.workflow_config.role_statements, [])) > 0
}


# =============================================================================
# STATE MACHINE IAM ROLE
# =============================================================================

data "aws_iam_policy_document" "assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["states.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.current_account]
    }
  }
}

resource "aws_iam_role" "workflow" {
  name               = local.workflow_role_name
  description        = "State machine execution role for workflow '${var.workflow_config.name}'"
  assume_role_policy = data.aws_iam_policy_document.assume_role.json
  tags               = local.workflow_base_tags
}


# =============================================================================
# STATE MACHINE IAM - BASE PERMISSIONS
# =============================================================================

data "aws_iam_policy_document" "base" {
  # CloudWatch Events for state transitions
  statement {
    sid       = "AllowStateTransitionEvents"
    effect    = "Allow"
    actions   = ["events:PutEvents"]
    resources = ["*"]
  }

  # Batch management permissions (if batch tasks exist)
  dynamic "statement" {
    for_each = local.has_batch_tasks_in_config ? [1] : []
    content {
      sid    = "AllowBatchJobManagement"
      effect = "Allow"
      actions = [
        "batch:DescribeJobs",
        "batch:TerminateJob"
      ]
      resources = ["*"]
    }
  }

  # EventBridge rule for batch job monitoring
  dynamic "statement" {
    for_each = local.has_batch_tasks_in_config ? [1] : []
    content {
      sid    = "AllowBatchEventRule"
      effect = "Allow"
      actions = [
        "events:PutTargets",
        "events:PutRule",
        "events:DescribeRule"
      ]
      resources = ["arn:aws:events:${local.current_region}:${local.current_account}:rule/StepFunctionsGetEventsForBatchJobsRule"]
    }
  }
}

resource "aws_iam_role_policy" "base" {
  name_prefix = "${local.state_machine_name}-base-"
  role        = aws_iam_role.workflow.name
  policy      = data.aws_iam_policy_document.base.json
}


# =============================================================================
# STATE MACHINE IAM - TASK INVOCATION PERMISSIONS
# =============================================================================

data "aws_iam_policy_document" "tasks" {
  count = (local.has_lambda_tasks_in_config || local.has_batch_tasks_in_config) ? 1 : 0

  # Lambda invocation
  dynamic "statement" {
    for_each = local.has_lambda_tasks_in_config ? [1] : []
    content {
      sid       = "AllowLambdaInvoke"
      effect    = "Allow"
      actions   = ["lambda:InvokeFunction"]
      resources = local.workflow_lambda_arns
    }
  }

  # Batch job submission
  dynamic "statement" {
    for_each = local.has_batch_tasks_in_config ? [1] : []
    content {
      sid       = "AllowBatchSubmitJob"
      effect    = "Allow"
      actions   = ["batch:SubmitJob"]
      resources = local.workflow_batch_resources
    }
  }
}

resource "aws_iam_role_policy" "tasks" {
  count = (local.has_lambda_tasks_in_config || local.has_batch_tasks_in_config) ? 1 : 0

  name_prefix = "${local.state_machine_name}-tasks-"
  role        = aws_iam_role.workflow.name
  policy      = data.aws_iam_policy_document.tasks[0].json
}


# =============================================================================
# STATE MACHINE IAM - CUSTOM PERMISSIONS
# =============================================================================

data "aws_iam_policy_document" "custom" {
  count = local.has_custom_role_statements ? 1 : 0

  dynamic "statement" {
    for_each = var.workflow_config.role_statements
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
  count = local.has_custom_role_statements ? 1 : 0

  name_prefix = "${local.state_machine_name}-custom-"
  role        = aws_iam_role.workflow.name
  policy      = data.aws_iam_policy_document.custom[0].json
}


# =============================================================================
# STATE MACHINE
# =============================================================================

resource "aws_sfn_state_machine" "workflow" {
  name       = local.state_machine_name
  role_arn   = aws_iam_role.workflow.arn
  definition = local.state_machine_json
  publish    = var.workflow_config.publish
  tags       = local.workflow_base_tags

  depends_on = [
    module.task_lambda,
    module.task_batch,
    aws_iam_role_policy.base,
    aws_iam_role_policy.tasks,
    aws_iam_role_policy.custom,
  ]
}
