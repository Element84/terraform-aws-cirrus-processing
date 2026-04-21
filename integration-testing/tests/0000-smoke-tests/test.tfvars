# =============================================================================
# TEST: 0000-smoke-tests
# =============================================================================
# Basic Batch workflow on EC2 compute.
# Validates: EC2 batch execution, minimal configuration.
# =============================================================================

# Point to test-specific definition directories (relative to base-infra)
compute_definitions_dir  = "../tests/0000-smoke-tests/compute"
workflow_definitions_dir = "../tests/0000-smoke-tests/workflows"
feeder_definitions_dir   = "../tests/0000-smoke-tests/feeders"

# Compute definition variables
compute_definitions_variables = {
  shared         = { max_vcpus = 4, min_vcpus = 2 }
  test-ec2-basic = { max_vcpus = 2, state = "ENABLED" }
}

# Workflow definition variables (image details auto-injected from mock-infra)
workflow_definitions_variables = {
  shared               = {}
  test-batch-ec2-basic = { wait_task_memory = "2048", config_value = "test-value" }
}
