# =============================================================================
# OUTPUTS
# =============================================================================

# Cirrus Core outputs
output "cirrus_process_sqs_queue_arn" {
  description = "ARN of the Cirrus process queue"
  value       = module.cirrus.cirrus_process_sqs_queue_arn
}

output "cirrus_process_sqs_queue_url" {
  description = "URL of the Cirrus process queue"
  value       = module.cirrus.cirrus_process_sqs_queue_url
}

output "cirrus_data_bucket" {
  description = "Cirrus data bucket name"
  value       = module.cirrus.cirrus_data_bucket
}

output "cirrus_payload_bucket" {
  description = "Cirrus payload bucket name"
  value       = module.cirrus.cirrus_payload_bucket
}

output "cirrus_process_queue" {
  description = "Cirrus process queue for feeder tests."
  value = {
    url = module.cirrus.cirrus_process_sqs_queue_url
    arn = module.cirrus.cirrus_process_sqs_queue_arn
  }
}

output "s3_trigger" {
  description = "S3 bucket for feeder trigger tests."
  value = {
    bucket_name = aws_s3_bucket.feeder_trigger.bucket
    bucket_arn  = aws_s3_bucket.feeder_trigger.arn
  }
}

output "sns_trigger" {
  description = "SNS topic for feeder trigger tests."
  value = {
    topic_name = aws_sns_topic.feeder_trigger.name
    topic_arn  = aws_sns_topic.feeder_trigger.arn
  }
}

output "code_artifacts_bucket" {
  description = "S3 bucket for test code artifacts."
  value = {
    bucket_name = aws_s3_bucket.code_artifacts.bucket
    bucket_arn  = aws_s3_bucket.code_artifacts.arn
  }
}

output "lambda_zips" {
  description = "Lambda function zip packages uploaded to S3."
  value = {
    feeder_basic = {
      s3_bucket = aws_s3_object.feeder_zip.bucket
      s3_key    = aws_s3_object.feeder_zip.key
      s3_uri    = "s3://${aws_s3_object.feeder_zip.bucket}/${aws_s3_object.feeder_zip.key}"
      etag      = aws_s3_object.feeder_zip.etag
      handler   = "lambda_function.handler"
      runtime   = "python3.13"
    }
  }
}
output "docker_images" {
  description = "Docker images built and pushed to ECR."
  value = {
    wait = {
      registry   = local.ecr_registry
      repository = local.ecr_repository_name
      tag        = local.wait_image_tag
      full_uri   = local.wait_image_uri
    }
    wait_arm64 = {
      registry   = local.ecr_registry
      repository = local.ecr_repository_name
      tag        = local.wait_image_tag_arm64
      full_uri   = local.wait_image_uri_arm64
    }
  }
  depends_on = [null_resource.wait_image, null_resource.wait_image_arm64]
}

# Completion tracking outputs
output "completion_queue" {
  description = "SQS queue for Step Functions completion events."
  value = {
    url = aws_sqs_queue.completion.url
    arn = aws_sqs_queue.completion.arn
  }
}

output "completion_event_rule" {
  description = "EventBridge rule for Step Functions completion events."
  value = {
    name = aws_cloudwatch_event_rule.sfn_completion.name
    arn  = aws_cloudwatch_event_rule.sfn_completion.arn
  }
}

# DLQ outputs for failure detection
output "cirrus_process_dlq_url" {
  description = "Cirrus process queue DLQ URL for failure detection"
  value       = module.cirrus.cirrus_process_dead_letter_sqs_queue_url
}

output "cirrus_process_dlq_arn" {
  description = "Cirrus process queue DLQ ARN for failure detection"
  value       = module.cirrus.cirrus_process_dead_letter_sqs_queue_arn
}

# Test execution role outputs
output "test_execution_roles" {
  description = "Test execution roles for execution_role_arn override testing"
  value = {
    role_1 = {
      arn  = aws_iam_role.test_exec_role_1.arn
      name = aws_iam_role.test_exec_role_1.name
    }
    role_2 = {
      arn  = aws_iam_role.test_exec_role_2.arn
      name = aws_iam_role.test_exec_role_2.name
    }
  }
}

# Launch template outputs
output "test_launch_template" {
  description = "Test launch template for EC2 compute environment"
  value = {
    id   = aws_launch_template.test_batch.id
    name = aws_launch_template.test_batch.name
  }
}
