output "template_vars" {
  description = "Template variables from all definition types for use in resource configurations."
  value       = module.root.template_vars
}

output "definitions_loader_results" {
  description = "Summary of loaded definitions across all definition types."
  value       = module.root.definitions_loader_results
}

output "feeders" {
  description = "Feeder outputs for all defined event sources and triggers."
  value       = module.root.feeders
}

output "compute" {
  description = "Compute environment outputs for all defined compute resources."
  value       = module.root.compute
}

output "workflows" {
  description = "Workflow outputs for all defined workflows and orchestrations."
  value       = module.root.workflows
}
