output "template_vars" {
  description = "Template variables from all definition types for use in resource configurations."
  value = {
    feeder   = length(module.feeder_definitions.loader_results) > 0 ? module.feeder_definitions.vars_all : null
    compute  = length(module.compute_definitions.loader_results) > 0 ? module.compute_definitions.vars_all : null
    workflow = length(module.workflow_definitions.loader_results) > 0 ? module.workflow_definitions.vars_all : null
  }
}

output "definitions_loader_results" {
  description = "Summary of loaded definitions across all definition types."
  value = {
    feeder   = module.feeder_definitions.loader_results
    compute  = module.compute_definitions.loader_results
    workflow = module.workflow_definitions.loader_results
  }
}

output "feeders" {
  description = "Feeder outputs for all defined event sources and triggers."
  value = {
    for name, feeder_module in module.feeder :
    name => feeder_module.feeder
  }
}

output "compute" {
  description = "Compute environment outputs for all defined compute resources."
  value = {
    for name, compute_module in module.compute :
    name => compute_module.compute
  }
}

output "workflows" {
  description = "Workflow outputs for all defined workflows and orchestrations."
  value = {
    for name, workflow_module in module.workflow :
    name => {
      state_machine = workflow_module.state_machine
      tasks         = workflow_module.tasks
    }
  }
}
