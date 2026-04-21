# =============================================================================
# TEST SUITE DEPENDENCIES (NEW FRAMEWORK)
# =============================================================================
# Infrastructure required by test suite that isn't part of the modules under
# test. Deployed once and reused across test runs.
#
# This is a self-contained version for the new Python test framework,
# with added EventBridge + SQS completion tracking infrastructure.
#
# Usage:
#   cd test-suite-new/infra/dependencies
#   terraform init
#   terraform apply -var-file=../base.tfvars
# =============================================================================

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# =============================================================================
# VPC DATA (auto-discovery fallback)
# =============================================================================
# Provides VPC, subnet, and security group values when not explicitly set.
# Explicit variable values always take precedence over auto-discovered values.

module "vpc_data" {
  source = "../vpc-data"
}

locals {
  vpc_id                 = var.vpc_id != null ? var.vpc_id : module.vpc_data.vpc_id
  vpc_subnet_ids         = var.vpc_subnet_ids != null ? var.vpc_subnet_ids : module.vpc_data.subnet_ids
  vpc_security_group_ids = var.vpc_security_group_ids != null ? var.vpc_security_group_ids : [module.vpc_data.security_group_id]
}

# =============================================================================
# ECR REPOSITORY
# =============================================================================
# ECR repository for test Docker images

resource "aws_ecr_repository" "wait_stac_task" {
  name = "${var.resource_prefix}-test-images/wait-stac-task"

  image_scanning_configuration {
    scan_on_push = false
  }

  force_delete = true

  tags = {
    Purpose = "Integration testing Docker images"
  }
}

# =============================================================================
# CIRRUS CORE MODULE
# =============================================================================
# Deploy actual Cirrus core infrastructure instead of mocking it.
# This provides the process queue, process lambda, and all core Cirrus resources.

module "cirrus" {
  source = "git::https://github.com/Element84/filmdrop-aws-tf-modules.git//modules/cirrus?ref=v3.0.0"

  # Required parameters
  resource_prefix        = var.resource_prefix
  project_name           = var.project_name
  environment            = var.environment
  vpc_id                 = local.vpc_id
  vpc_subnet_ids         = local.vpc_subnet_ids
  vpc_security_group_ids = local.vpc_security_group_ids

  # Cirrus configuration from cirrus_inputs
  cirrus_data_bucket                                        = var.cirrus_inputs.cirrus_data_bucket
  cirrus_payload_bucket                                     = var.cirrus_inputs.cirrus_payload_bucket
  cirrus_log_level                                          = var.cirrus_inputs.cirrus_log_level
  deploy_alarms                                             = var.cirrus_inputs.deploy_alarms
  warning_sns_topic_arn                                     = var.cirrus_inputs.warning_sns_topic_arn
  critical_sns_topic_arn                                    = var.cirrus_inputs.critical_sns_topic_arn
  api_settings                                              = var.cirrus_inputs.api_settings
  cirrus_process_lambda_timeout                             = var.cirrus_inputs.cirrus_process_lambda_timeout
  cirrus_process_lambda_memory                              = var.cirrus_inputs.cirrus_process_lambda_memory
  cirrus_process_lambda_reserved_concurrency                = var.cirrus_inputs.cirrus_process_lambda_reserved_concurrency
  cirrus_process_sqs_timeout                                = var.cirrus_inputs.cirrus_process_sqs_timeout
  cirrus_process_sqs_max_receive_count                      = var.cirrus_inputs.cirrus_process_sqs_max_receive_count
  cirrus_update_state_lambda_timeout                        = var.cirrus_inputs.cirrus_update_state_lambda_timeout
  cirrus_update_state_lambda_memory                         = var.cirrus_inputs.cirrus_update_state_lambda_memory
  cirrus_pre_batch_lambda_timeout                           = var.cirrus_inputs.cirrus_pre_batch_lambda_timeout
  cirrus_pre_batch_lambda_memory                            = var.cirrus_inputs.cirrus_pre_batch_lambda_memory
  cirrus_post_batch_lambda_timeout                          = var.cirrus_inputs.cirrus_post_batch_lambda_timeout
  cirrus_post_batch_lambda_memory                           = var.cirrus_inputs.cirrus_post_batch_lambda_memory
  cirrus_timestream_magnetic_store_retention_period_in_days = var.cirrus_inputs.cirrus_timestream_magnetic_store_retention_period_in_days
  cirrus_timestream_memory_store_retention_period_in_hours  = var.cirrus_inputs.cirrus_timestream_memory_store_retention_period_in_hours
  cirrus_lambda_version                                     = var.cirrus_inputs.cirrus_lambda_version
  cirrus_lambda_pyversion                                   = var.cirrus_inputs.cirrus_lambda_pyversion
}


# =============================================================================
# S3 BUCKET (for S3 trigger tests)
# =============================================================================

resource "aws_s3_bucket" "feeder_trigger" {
  bucket = "${var.resource_prefix}-test-feeder-trigger"

  force_destroy = true

  tags = {
    Purpose = "Feeder trigger testing"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "feeder_trigger" {
  bucket = aws_s3_bucket.feeder_trigger.id

  rule {
    id     = "cleanup-test-objects"
    status = "Enabled"

    expiration {
      days = 1
    }
  }
}


# =============================================================================
# SNS TOPIC (for SNS trigger tests)
# =============================================================================

resource "aws_sns_topic" "feeder_trigger" {
  name = "${var.resource_prefix}-test-feeder-trigger"

  tags = {
    Purpose = "Feeder trigger testing"
  }
}


# =============================================================================
# CODE ARTIFACTS BUCKET
# =============================================================================

resource "aws_s3_bucket" "code_artifacts" {
  bucket = "${var.resource_prefix}-test-code-artifacts"

  force_destroy = true

  tags = {
    Purpose = "Test code artifacts"
  }
}


# =============================================================================
# LAMBDA ZIP PACKAGES
# =============================================================================

# Package feeder-zip Lambda function
data "archive_file" "feeder_zip" {
  type        = "zip"
  source_dir  = "${path.module}/src/feeder-zip"
  output_path = "${path.module}/.artifacts/feeder-lambda.zip"

  excludes = [
    "venv",
    ".venv",
    "test_lambda.py",
    "test-fixtures",
    "requirements-dev.txt",
    "README.md",
    "__pycache__",
    "*.pyc",
    ".pytest_cache"
  ]
}

# Upload feeder-zip to S3
resource "aws_s3_object" "feeder_zip" {
  bucket = aws_s3_bucket.code_artifacts.id
  key    = "lambda/feeder-basic/feeder-lambda.zip"
  source = data.archive_file.feeder_zip.output_path

  etag = data.archive_file.feeder_zip.output_md5
}



# =============================================================================
# DOCKER IMAGES
# =============================================================================

locals {
  current_account = data.aws_caller_identity.current.account_id
  current_region  = data.aws_region.current.id

  # ECR configuration - use repository created by this module
  ecr_repository_name = aws_ecr_repository.wait_stac_task.name
  ecr_registry        = "${local.current_account}.dkr.ecr.${local.current_region}.amazonaws.com"

  # Image tags (internal only - not exposed as variables)
  wait_image_tag       = "test"
  wait_image_tag_arm64 = "test-arm64"

  # Full image URIs for outputs
  wait_image_uri       = "${local.ecr_registry}/${local.ecr_repository_name}:${local.wait_image_tag}"
  wait_image_uri_arm64 = "${local.ecr_registry}/${local.ecr_repository_name}:${local.wait_image_tag_arm64}"
}

# Build and push the wait-stac-task Docker image to ECR (x86_64)
resource "null_resource" "wait_image" {
  triggers = {
    # Rebuild when Dockerfile or push script changes
    dockerfile_hash = filemd5("${path.module}/src/wait-stac-task-image/Dockerfile")
    script_hash     = filemd5("${path.module}/src/wait-stac-task-image/build_and_push.sh")

    # Rebuild when ECR configuration changes
    ecr_registry   = local.ecr_registry
    ecr_repository = local.ecr_repository_name
    image_tag      = local.wait_image_tag

    # Always rebuild (since we can't detect all code changes)
    timestamp = timestamp()
  }

  provisioner "local-exec" {
    command     = "./build_and_push.sh"
    working_dir = "${path.module}/src/wait-stac-task-image"

    environment = {
      ECR_REGISTRY = local.ecr_registry
      ECR_REPO     = local.ecr_repository_name
      IMAGE_TAG    = local.wait_image_tag
      AWS_REGION   = local.current_region
    }
  }

  lifecycle {
    ignore_changes = [triggers["timestamp"]]
  }
}

# Build and push the wait-stac-task Docker image to ECR (ARM64)
resource "null_resource" "wait_image_arm64" {
  triggers = {
    # Rebuild when Dockerfile or push script changes
    dockerfile_hash = filemd5("${path.module}/src/wait-stac-task-image/Dockerfile")
    script_hash     = filemd5("${path.module}/src/wait-stac-task-image/build_and_push_arm64.sh")

    # Rebuild when ECR configuration changes
    ecr_registry   = local.ecr_registry
    ecr_repository = local.ecr_repository_name
    image_tag      = local.wait_image_tag_arm64

    # Always rebuild (since we can't detect all code changes)
    timestamp = timestamp()
  }

  provisioner "local-exec" {
    command     = "./build_and_push_arm64.sh"
    working_dir = "${path.module}/src/wait-stac-task-image"

    environment = {
      ECR_REGISTRY = local.ecr_registry
      ECR_REPO     = local.ecr_repository_name
      IMAGE_TAG    = local.wait_image_tag_arm64
      AWS_REGION   = local.current_region
    }
  }

  lifecycle {
    ignore_changes = [triggers["timestamp"]]
  }
}


# =============================================================================
# TEST EXECUTION ROLES (for execution role override tests)
# =============================================================================
# These roles are used to test the execution_role_arn override feature.
# They have minimal permissions just to prove the override is working.

# IAM Role - Test Execution Role 1 (for EC2 task override test)
resource "aws_iam_role" "test_exec_role_1" {
  name        = "${var.resource_prefix}-test-exec-role-1"
  description = "Test execution role 1 for execution_role_arn override testing"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRole"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
        Condition = {
          ArnEquals = {
            "aws:SourceArn" = "arn:aws:ecs:${data.aws_region.current.id}:${data.aws_caller_identity.current.account_id}:*"
          }
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.current.account_id
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "test_exec_role_1" {
  role       = aws_iam_role.test_exec_role_1.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# IAM Role - Test Execution Role 2 (for Fargate task override test)
resource "aws_iam_role" "test_exec_role_2" {
  name        = "${var.resource_prefix}-test-exec-role-2"
  description = "Test execution role 2 for execution_role_arn override testing"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRole"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
        Condition = {
          ArnEquals = {
            "aws:SourceArn" = "arn:aws:ecs:${data.aws_region.current.id}:${data.aws_caller_identity.current.account_id}:*"
          }
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.current.account_id
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "test_exec_role_2" {
  role       = aws_iam_role.test_exec_role_2.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}


# =============================================================================
# COMPLETION TRACKING INFRASTRUCTURE
# =============================================================================
# EventBridge rule captures Step Functions execution status changes directly.
# This allows us to track completion without relying on Cirrus public topic,
# which alters the payload format. We want to test state machine completion
# with the original payload structure.

# SQS Queue for completion events
resource "aws_sqs_queue" "completion" {
  name_prefix = "${var.resource_prefix}-completion-"

  # Events are ephemeral - 5 minute retention
  message_retention_seconds  = 300
  visibility_timeout_seconds = 30

  # No DLQ needed - completion events are transient
}

# SQS Queue policy allowing EventBridge to send messages
resource "aws_sqs_queue_policy" "completion" {
  queue_url = aws_sqs_queue.completion.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowEventBridgeSendMessage"
        Effect = "Allow"
        Principal = {
          Service = "events.amazonaws.com"
        }
        Action   = "sqs:SendMessage"
        Resource = aws_sqs_queue.completion.arn
        Condition = {
          ArnEquals = {
            "aws:SourceArn" = aws_cloudwatch_event_rule.sfn_completion.arn
          }
        }
      }
    ]
  })
}

# EventBridge rule to capture Step Functions state changes
resource "aws_cloudwatch_event_rule" "sfn_completion" {
  name        = "${var.resource_prefix}-sfn-completion"
  description = "Captures Step Functions execution completions for test tracking"

  event_pattern = jsonencode({
    source      = ["aws.states"]
    detail-type = ["Step Functions Execution Status Change"]
    detail = {
      stateMachineArn = [{
        prefix = "arn:aws:states:${local.current_region}:${local.current_account}:stateMachine:${var.resource_prefix}-"
      }]
      status = ["SUCCEEDED", "FAILED", "TIMED_OUT", "ABORTED"]
    }
  })
}

# Target: route completion events to SQS
resource "aws_cloudwatch_event_target" "sfn_completion_sqs" {
  rule      = aws_cloudwatch_event_rule.sfn_completion.name
  target_id = "completion-queue"
  arn       = aws_sqs_queue.completion.arn
}


# =============================================================================
# LAUNCH TEMPLATE (for EC2 launch template tests)
# =============================================================================
# Test launch template with user data and block device mappings

resource "aws_launch_template" "test_batch" {
  name_prefix = "${var.resource_prefix}-test-batch-"
  description = "Test launch template for AWS Batch compute environment"

  # User data script (base64 encoded)
  user_data = base64encode(<<-EOF
    #!/bin/bash
    echo "Test launch template initialized"
    echo "LAUNCH_TEMPLATE_TEST=true" >> /etc/environment
  EOF
  )

  # Block device mappings
  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_size           = 50
      volume_type           = "gp3"
      delete_on_termination = true
      encrypted             = true
    }
  }

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name    = "${var.resource_prefix}-test-batch-instance"
      Purpose = "Launch template testing"
    }
  }

  tag_specifications {
    resource_type = "volume"

    tags = {
      Name    = "${var.resource_prefix}-test-batch-volume"
      Purpose = "Launch template testing"
    }
  }

  tags = {
    Purpose = "Launch template testing"
  }
}
