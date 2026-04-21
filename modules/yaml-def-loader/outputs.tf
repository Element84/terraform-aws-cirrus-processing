# =============================================================================
# YAML DEFINITION LOADER MODULE - OUTPUTS
# =============================================================================

output "as_hcl" {
  description = <<-DESC
    Map of loaded definitions, keyed by the definition name.
    Each value is the fully templated and parsed YAML definition as an HCL object.
  DESC
  value       = local.definitions

  depends_on = [terraform_data.definitions_are_valid]
}

output "loader_results" {
  description = <<-DESC
    Results from the definition loader; definition paths keyed by name.
  DESC
  value = {
    for def_path, name in local.names :
    name => def_path
  }

  depends_on = [terraform_data.definitions_are_valid]
}

output "vars_all" {
  description = <<-DESC
    Map of all variables used during definition templating, including resolved
    builtin values from cirrus-core.
  DESC
  value       = local.vars_all

  depends_on = [terraform_data.definitions_are_valid]
}
