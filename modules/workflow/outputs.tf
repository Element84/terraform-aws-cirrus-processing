output "state_machine" {
  description = "State machine details."
  value = {
    arn      = aws_sfn_state_machine.workflow.arn
    name     = aws_sfn_state_machine.workflow.name
    role_arn = aws_iam_role.workflow.arn
  }
}

output "tasks" {
  description = "Task outputs, keyed by task name."
  value = {
    for name, _ in merge(local.lambda_tasks, local.batch_tasks) : name => {
      lambda = try({
        function_arn = module.task_lambda[name].function_arn
        role_arn     = module.task_lambda[name].role_arn
      }, null)
      batch = try({
        job_definition_arn = module.task_batch[name].job_definition_arn
        job_queue_arn      = module.task_batch[name].job_queue_arn
        role_arn           = module.task_batch[name].role_arn
      }, null)
    }
  }
}
