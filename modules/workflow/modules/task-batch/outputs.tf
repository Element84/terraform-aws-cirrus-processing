output "job_definition_arn" {
  description = "ARN of the Batch job definition."
  value       = aws_batch_job_definition.this.arn
}

output "job_definition_arn_prefix" {
  description = "ARN prefix of the Batch job definition (without revision number)."
  value       = aws_batch_job_definition.this.arn_prefix
}

output "job_queue_arn" {
  description = "ARN of the Batch job queue."
  value       = var.job_queue_arn
}

output "role_arn" {
  description = "ARN of the Batch job role."
  value       = aws_iam_role.job.arn
}

output "share_identifier" {
  description = "Share identifier for fair share scheduling (if provided)."
  value       = var.task_config.batch.share_identifier
}
