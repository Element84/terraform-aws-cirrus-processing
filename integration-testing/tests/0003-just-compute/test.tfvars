# =============================================================================
# TEST: 0003-just-compute
# =============================================================================
# Single Batch compute.
# Validates: compute can be deployed without other components.
# =============================================================================

# Point to test-specific definition directories (relative to base-infra)
compute_definitions_dir = "../tests/0003-just-compute/compute"

# Compute definition variables (image details auto-injected from mock-infra)
compute_definitions_variables = {
  shared = {}

  # EC2 on-demand with optimal instance selection
  bc-ec2-optimal-standalone = {
    max_vcpus = 2
    min_vcpus = 0
    state     = "ENABLED"
  }
}
