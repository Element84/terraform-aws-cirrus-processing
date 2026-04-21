# =============================================================================
# TEST: 0004-just-workflows
# =============================================================================
# Single Lambda workflow.
# Validates: workflows can be deployed without other components.
# =============================================================================

# Point to test-specific definition directories (relative to base-infra)
workflow_definitions_dir = "../tests/0004-just-workflows/workflows"
compute_definitions_dir  = null
# feeder_definitions_dir   = null  # test unset == null

# Workflow definition variables (image details auto-injected from mock-infra)
workflow_definitions_variables = {
  shared = {}
}
