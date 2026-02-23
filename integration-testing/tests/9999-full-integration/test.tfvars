# =============================================================================
# TEST: 9999-full-integration
# =============================================================================
# Comprehensive integration test deploying multiple compute/feeder/workflow
# variants simultaneously to maximize coverage with minimal deploy/destroy cycles.
#
# Strategy: Deploy all resources once, test all combinations via payloads.
# =============================================================================

# Point to test-specific definition directories (relative to base-infra)
compute_definitions_dir  = "../tests/9999-full-integration/compute"
feeder_definitions_dir   = "../tests/9999-full-integration/feeders"
workflow_definitions_dir = "../tests/9999-full-integration/workflows"

# =============================================================================
# Compute Definition Variables
# =============================================================================
compute_definitions_variables = {
  shared = {
    min_vcpus = 0 # Fargate doesn't use min, EC2 will override
  }

  # EC2 on-demand with optimal instance selection
  bc-ec2-optimal = {
    max_vcpus = 4
    min_vcpus = 2
    state     = "ENABLED"
  }

  # EC2 on-demand with specific instance types
  bc-ec2-specific = {
    max_vcpus = 4
    min_vcpus = 2
    state     = "ENABLED"
  }

  # EC2 Spot instances
  bc-spot-basic = {
    max_vcpus      = 4
    min_vcpus      = 0
    state          = "ENABLED"
    bid_percentage = 80
  }

  # Fargate serverless
  bc-fargate-basic = {
    max_vcpus = 4
    state     = "ENABLED"
  }

  # Fargate Spot (serverless spot pricing)
  bc-fargate-spot = {
    max_vcpus = 4
    state     = "ENABLED"
  }

  # Fair share scheduling (EC2 with fair share policy)
  bc-fair-share = {
    max_vcpus           = 4
    min_vcpus           = 0
    state               = "ENABLED"
    compute_reservation = 50
    share_decay_seconds = 3600
  }

  # EC2 with launch template (user data, block device mappings)
  bc-ec2-launch-template = {
    max_vcpus = 4
    min_vcpus = 0
    state     = "ENABLED"
  }
}

# =============================================================================
# Feeder Definition Variables
# =============================================================================
feeder_definitions_variables = {
  shared = {} # Auto-injected from mock-infra
}

# =============================================================================
# Workflow Definition Variables
# =============================================================================
# PATTERN: Task-namespaced variables (RECOMMENDED for multi-task workflows)
#
# Structure:
#   workflow-name = {
#     task-name = {
#       var1 = "value"
#       var2 = "value"
#     }
#   }
#
# Access in definition.yaml:
#   ${workflow-name.task-name.var1}
#
# BACKWARD COMPATIBILITY: Flat variables still work:
#   workflow-name = { flat_var = "value" }
#   ${workflow-name.flat_var}
#
# Both patterns can coexist in the same workflow for gradual migration.
# =============================================================================

workflow_definitions_variables = {
  shared = {}

  # Batch workflow on EC2 optimal (using task-namespaced pattern)
  wf-batch-ec2 = {
    task-wait = {
      memory       = "2048"
      config_value = "ec2-test-value"
    }
  }

  # Batch workflow on Fargate (using task-namespaced pattern)
  wf-batch-fargate = {
    task-wait = {
      memory       = "2048"
      config_value = "fargate-test-value"
    }
  }

  # Batch workflow on Spot (using task-namespaced pattern)
  wf-batch-spot = {
    task-wait = {
      memory       = "2048"
      config_value = "spot-test-value"
    }
  }

  # Batch workflow on Fargate Spot (using task-namespaced pattern)
  wf-batch-fargate-spot = {
    task-wait = {
      memory       = "2048"
      config_value = "fargate-spot-test-value"
    }
  }

  # Batch workflow with retry strategy (using task-namespaced pattern)
  # Demonstrates: retry_strategy with attempts and evaluate_on_exit
  wf-batch-retry = {
    task-retry = {
      memory         = "2048"
      config_value   = "retry-test-value"
      retry_attempts = 3
    }
  }

  # Lambda task workflow (using task-namespaced pattern)
  wf-lambda-basic = {
    task-wait = {
      config_value = "lambda-task-value"
    }
  }

  # Lambda complex workflow with all configuration options (using task-namespaced pattern)
  wf-lambda-complex = {
    task-wait = {
      resolve_ecr_tag_to_digest = true
      timeout_seconds           = 120
      memory_mb                 = 1024
      ephemeral_storage_mb      = 1024
      custom_env_var            = "complex-lambda-custom-value"
      processing_mode           = "advanced"
    }
  }

  # Lambda concurrency workflow (using task-namespaced pattern)
  # Demonstrates: provisioned and reserved concurrency
  wf-lambda-concurrency = {
    task-wait = {
      config_value                      = "concurrency-test-value"
      provisioned_concurrent_executions = 1
      reserved_concurrent_executions    = 2
    }
  }

  # Multi-task workflow (using task-namespaced pattern)
  # Demonstrates: Lambda -> Batch -> Lambda chaining
  wf-multi-task = {
    pre-process = {
      config_value = "pre-process-value"
    }
    compute = {
      memory       = "2048"
      config_value = "compute-value"
    }
    post-process = {
      config_value = "post-process-value"
    }
  }

  # Passthrough workflow (zero tasks)
  # Demonstrates: Simple pass-through with no task execution
  wf-passthrough = {}

  # Execution role override workflow (3 tasks chained)
  # Demonstrates: EC2 with override -> Fargate auto-create -> Fargate with override
  wf-execution-role-override = {
    task-ec2-with-override = {
      memory = "2048"
    }
    task-fargate-auto-create = {
      memory = "512"
    }
    task-fargate-with-override = {
      memory = "512"
    }
  }

  # Fair share scheduling workflow (2 tasks chained)
  # Demonstrates: share_identifier, scheduling_priority, fair share queue
  wf-batch-fair-share = {
    high-priority-task = {
      memory              = "2048"
      config_value        = "high-priority-value"
      timeout_seconds     = 300
      scheduling_priority = 10
    }
    low-priority-task = {
      memory              = "1024"
      config_value        = "low-priority-value"
      timeout_seconds     = 300
      scheduling_priority = 5
    }
  }

  # Sequential batch workflow with ECR tag resolution (3 tasks chained)
  # Demonstrates: Batch-only sequential chaining, resolve_ecr_tag_to_digest, multi-compute
  wf-batch-sequential-ecr = {
    task-1 = {
      memory                    = "2048"
      config_value              = "seq-task-1-value"
      resolve_ecr_tag_to_digest = true
    }
    task-2 = {
      memory       = "512"
      config_value = "seq-task-2-value"
    }
    task-3 = {
      memory       = "2048"
      config_value = "seq-task-3-value"
    }
  }

  # Parallel tasks workflow (3 tasks concurrent)
  # Demonstrates: Parallel execution, multi-compute (EC2 + Fargate + Spot)
  wf-parallel-tasks = {
    task-ec2 = {
      memory       = "2048"
      config_value = "parallel-ec2-value"
    }
    task-fargate = {
      memory       = "512"
      config_value = "parallel-fargate-value"
    }
    task-spot = {
      memory       = "1024"
      config_value = "parallel-spot-value"
    }
  }

  # Lambda ARM64 workflow
  # Demonstrates: Lambda with ARM64 architecture
  wf-lambda-arm64 = {
    task-wait = {
      config_value              = "arm64-test-value"
      resolve_ecr_tag_to_digest = true
    }
  }

  # Batch with launch template workflow
  # Demonstrates: EC2 compute with custom launch template
  wf-batch-launch-template = {
    task-wait = {
      memory       = "2048"
      config_value = "launch-template-test-value"
    }
  }

  # Lambda timeout workflow
  # Demonstrates: Lambda timeout enforcement (timeout: 5s, wait: 60s)
  wf-lambda-timeout = {
    task-wait = {
      config_value = "lambda-timeout-test-value"
    }
  }
}
