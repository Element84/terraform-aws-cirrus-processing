output "function_arn" {
  description = "ARN of the Lambda function."
  value       = aws_lambda_function.this.arn
}

output "function_name" {
  description = "Name of the Lambda function."
  value       = aws_lambda_function.this.function_name
}

output "role_arn" {
  description = "ARN of the Lambda execution role."
  value       = aws_iam_role.this.arn
}

output "alias_name" {
  description = "Name of the Lambda alias (if provisioned concurrency is enabled)."
  value       = try(aws_lambda_alias.provisioned[0].name, null)
}

output "alias_arn" {
  description = "ARN of the Lambda alias (if provisioned concurrency is enabled)."
  value       = try(aws_lambda_alias.provisioned[0].arn, null)
}

output "provisioned_concurrency_count" {
  description = "Number of provisioned concurrent executions."
  value       = var.task_config.lambda.provisioned_concurrent_executions
}
