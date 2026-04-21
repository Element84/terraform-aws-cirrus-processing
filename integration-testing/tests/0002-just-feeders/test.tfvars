# =============================================================================
# TEST: 0002-just-feeders
# =============================================================================
# Three simple feeders.
# Validates: feeders can be deployed without any other components.
# =============================================================================

# Point to test-specific definition directories (relative to base-infra)
workflow_definitions_dir = null
compute_definitions_dir  = null
feeder_definitions_dir   = "../tests/0002-just-feeders/feeders"

# Feeder definition variables (image details auto-injected from mock-infra)
feeder_definitions_variables = {
  shared = {}
}
