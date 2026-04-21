# =============================================================================
# TEST: 0000-smoke-tests
# =============================================================================
# Basic Batch workflow on EC2 compute.
# Validates: EC2 batch execution, minimal configuration.
# =============================================================================

# Flag used only in testing to keep sensitive values out of test.tfvars
testing__use_public_subnet = true

# Point to test-specific definition directories (relative to base-infra)
compute_definitions_dir  = "../tests/0001-public-subnet/compute"
workflow_definitions_dir = "../tests/0001-public-subnet/workflows"
feeder_definitions_dir   = "../tests/0001-public-subnet/feeders"

# Compute definition variables
compute_definitions_variables = {
  bc-ec2-basic-public = {
    max_vcpus = 4
    min_vcpus = 2
    state     = "ENABLED"
  }

  bc-fargate-basic-public = {
    max_vcpus = 4
    state     = "ENABLED"
  }
}

# Workflow definition variables (image details auto-injected from mock-infra)
workflow_definitions_variables = {
  wf-batch-ec2-public = {
    task-wait = {
      memory       = "2048"
      config_value = "ec2-test-value"
    }
  }

  wf-batch-fargate-public = {
    task-wait = {
      memory       = "2048"
      config_value = "fargate-test-value"
    }
  }

  # Lambda task workflow
  wf-lambda-public = {
    task-wait = {
      vpc_enabled  = false
      config_value = "lambda-task-value"
    }
  }
}
