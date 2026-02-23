output "compute" {
  description = "Compute environment outputs for use by workflow module."
  value = {
    name          = var.compute_config.name
    job_queue_arn = aws_batch_job_queue.this.arn
    is_fargate    = local.is_fargate
    is_public     = var.vpc_subnet_ids_are_public
  }
}
