output "feeder" {
  description = "Feeder resource outputs."
  value = {
    name = var.feeder_config.name

    # Lambda
    lambda_function_name           = aws_lambda_function.this.function_name
    lambda_function_arn            = aws_lambda_function.this.arn
    lambda_role_arn                = aws_iam_role.this.arn
    lambda_alias_name              = try(aws_lambda_alias.provisioned[0].name, null)
    lambda_alias_arn               = try(aws_lambda_alias.provisioned[0].arn, null)
    lambda_provisioned_concurrency = var.feeder_config.lambda.provisioned_concurrent_executions

    # SQS
    sqs_queue_url = aws_sqs_queue.main.url
    sqs_queue_arn = aws_sqs_queue.main.arn
    sqs_dlq_url   = aws_sqs_queue.dlq.url
    sqs_dlq_arn   = aws_sqs_queue.dlq.arn
  }
}
