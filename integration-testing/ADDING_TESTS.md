# Adding Integration Tests

Guide for adding tests to the integration testing suite.

## Overview

New tests are generally added in one of two ways:

- An addition to the `9999-full-integration` suite
  - For covering new feeder, compute, and workflow config permutations
- A new, independent suite
  - For covering specific functionality that the full suite cannot, such as deploying compute to a public subnet or testing isolated component configurations and deployments

**Generally speaking, add to 9999-full-integration unless you need isolated infrastructure.**

This guide uses `9999-full-integration` as the example throughout, but the same patterns apply to any test suite (e.g., `0000-smoke-tests` or custom suites). Simply replace `9999-full-integration` with your test suite name.

`9999-full-integration` uses a deploy-once, test-many strategy:

- Deploy a large set of resources once (compute environments, feeders, workflows)
- Test different scenarios via payloads without redeployment
- Maximize coverage while minimizing infrastructure spin up and teardown


## Quick Reference

```
integration-testing/
├── mock-infra/              # Shared test dependencies (Cirrus + test resources)
│   ├── main.tf              # Infrastructure (roles, buckets, images)
│   └── outputs.tf           # Exposed as ${shared.*} variables
├── base-infra/              # Wrapper that injects mock-infra outputs
│   └── main.tf              # Merges outputs into shared variables
└── tests/9999-full-integration/
    ├── workflows/           # Workflow definitions
    │   └── {name}/
    │       ├── definition.yaml       # Tasks and config
    │       └── state-machine.json    # Step Functions
    ├── test-payloads/       # Test payloads to submit, if any
    │   └── {NN}-{route}-{workflow}.json
    └── test.tfvars          # Template variables
```

## Adding a Test

### 1. Add Infrastructure Dependency (if needed)

Most tests use the set of dependency infrastructure as it is. Add new resources there only if testing a feature that requires them.

**Example:** Testing execution role override requires test IAM roles.

**File:** `mock-infra/main.tf`

```hcl
resource "aws_iam_role" "test_exec_role_1" {
  name = "${var.resource_prefix}-test-exec-role-1"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "sts:AssumeRole"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
    }]
  })
}
```

**File:** `mock-infra/outputs.tf`

```hcl
output "test_execution_roles" {
  value = {
    role_1 = { arn = aws_iam_role.test_exec_role_1.arn }
  }
}
```

**File:** `base-infra/main.tf` (add to `locals.test_shared_base`)

```hcl
test_exec_role_1_arn = try(data.terraform_remote_state.test_dependencies[0].outputs.test_execution_roles.role_1.arn, "")
```

### 2. Create Workflow

**Directory:** `tests/9999-full-integration/workflows/{workflow-name}/`

**File:** `definition.yaml`

```yaml
name: wf-batch-ec2
state_machine_filepath: ../tests/9999-full-integration/workflows/wf-batch-ec2/state-machine.json

tasks:
  - name: task-wait
    type: batch
    batch:
      compute_name: bc-ec2-optimal
      container_properties: |
        {
          "image": "${shared.ecr_registry}/${shared.wait_stac_task_ecr_repo}:${shared.wait_stac_task_image_tag}",
          "resourceRequirements": [
            {"type": "VCPU", "value": "1"},
            {"type": "MEMORY", "value": "${wf-batch-ec2.task-wait.memory}"}
          ],
          "environment": [
            {"name": "CONFIG_VALUE", "value": "${wf-batch-ec2.task-wait.config_value}"}
          ],
          "command": ["run", "Ref::url", "--output", "Ref::url_out"]
        }
      parameters:
        url: "replaced-at-job-submission"
        url_out: "replaced-at-job-submission"
```

**File:** `state-machine.json` (canonical batch pattern: pre-batch → batch → post-batch)

```json
{
  "Comment": "full-integration: Batch EC2",
  "StartAt": "task-wait",
  "States": {
    "wait": {
      "Type": "Parallel",
      "Branches": [{
        "StartAt": "task-wait-pre-batch",
        "States": {
          "task-wait-pre-batch": {
            "Type": "Task",
            "Resource": "${builtin.CIRRUS_PRE_BATCH_LAMBDA_ARN}",
            "Next": "task-wait-batch"
          },
          "task-wait-batch": {
            "Type": "Task",
            "Resource": "arn:aws:states:::batch:submitJob.sync",
            "Parameters": {
              "JobName": "task-wait",
              "JobQueue": "${tasks.task-wait.batch.job_queue_arn}",
              "JobDefinition": "${tasks.task-wait.batch.job_definition_arn}",
              "Parameters": { "url.$": "$.url", "url_out.$": "$.url_out" }
            },
            "Next": "task-wait-post-batch"
          },
          "task-wait-post-batch": { /* ... */ }
        }
      }],
      "OutputPath": "$[0]",
      "End": true
    }
  }
}
```

See [wf-batch-ec2/state-machine.json](tests/9999-full-integration/workflows/wf-batch-ec2/state-machine.json) for complete example.

### 3. Add Variables

**File:** `test.tfvars`

```hcl
workflow_definitions_variables = {
  shared = {}  # Auto-populated from mock-infra

  wf-batch-ec2 = {
    task-wait = {
      memory       = "2048"
      config_value = "ec2-test-value"
    }
  }
}
```

### 4. Create Test Payload

**File:** `test-payloads/00-sns-wf-batch-ec2.json`

**Naming:** `{NN}-{route}-{workflow}.json`

- `NN`: Sequence number (check existing files, use next number)
- `route`: `sns` or `s3` (feeder trigger type)
- `workflow`: Must match workflow name

```json
{
  "description": "full-integration--sns--wf-batch-ec2",
  "feeder": "feeder-sns-zip",
  "feeder-route": "sns",
  "workflow": "wf-batch-ec2",
  "tasks": {
    "wait": { "seconds": 5 }
  },
  "upload_options": { "path_template": "/data/${collection}/${id}/" }
}
```

**Note**: Test payloads are always used in the `9999-full-integration` suite, but you can omit the payloads entirely if you are only testing whether the infrastructure deploys successfully. The `test-payloads` directory should still exist in this case, albeit with just a `.gitkeep` file.

## Variable Access Patterns

**In definition.yaml and state-machine.json:**

- `${shared.variable_name}` - Auto-injected from mock-infra outputs
- `${workflow-name.task-name.variable_name}` - Task-namespaced variables from test.tfvars
- `${builtin.CIRRUS_*}` - Cirrus parameters (state-machine.json only)
- `${tasks.task-name.batch.*}` - Task outputs (state-machine.json only)

## Running Tests

**Deploy infrastructure dependencies** (always run before testing):

```bash
cd integration-testing
./run-test.sh --deploy-deps | tail -100
```

**Deploy test infrastructure:**

```bash
./run-test.sh 9999-full-integration --deploy | tail -100
```

**Submit payloads if present** (don't pipe - follow in foreground):

```bash
./run-test.sh 9999-full-integration --submit
```

**Full test** (deploy + submit):

```bash
./run-test.sh 9999-full-integration
```

**Destroy test infrastructure:**

```bash
./run-test.sh 9999-full-integration --destroy
```

**Destroy infrastructure dependencies:** (if done testing everything)

```bash
./run-test.sh --destroy-deps
```

**Important:**

- Always use `run-test.sh` - never AWS CLI directly (use AWS CLI for triage only)
- Do not submit partial payloads - use `run-test.sh` and target the test suite
- Pipe deployment output to `tail` to manage verbosity
- Run submit in foreground (not resumable if interrupted)

## Naming Conventions

| Resource | Pattern | Example |
|----------|---------|---------|
| Workflows | `wf-{feature}-{variant}` | `wf-batch-ec2`, `wf-lambda-arm64` |
| Tasks | `task-{description}` | `task-wait`, `pre-process` |
| Compute | `bc-{type}-{variant}` | `bc-ec2-optimal`, `bc-fargate-spot` |
| Feeders | `feeder-{trigger}-{source}` | `feeder-sns-zip`, `feeder-s3-zip` |

## Multi-Task Workflows

**Chain tasks in state-machine.json:**

```json
"task-1": { "OutputPath": "$[0]", "Next": "task-2" },
"task-2": { "OutputPath": "$[0]", "Next": "task-3" },
"task-3": { "OutputPath": "$[0]", "End": true }
```

**Provide variables for each task:**

```hcl
wf-multi-task = {
  task-1 = { memory = "512" }
  task-2 = { memory = "2048" }
  task-3 = { memory = "512" }
}
```

## Complete Example

See execution role override test:

- Infrastructure: [mock-infra/main.tf](mock-infra/main.tf) (test_exec_role_1, test_exec_role_2)
- Outputs: [mock-infra/outputs.tf](mock-infra/outputs.tf) (test_execution_roles)
- Variables: [base-infra/main.tf](base-infra/main.tf) (test_exec_role_1_arn)
- Workflow: [tests/9999-full-integration/workflows/wf-execution-role-override/](tests/9999-full-integration/workflows/wf-execution-role-override/)
- Config: [tests/9999-full-integration/test.tfvars](tests/9999-full-integration/test.tfvars) (wf-execution-role-override)
- Payload: [tests/9999-full-integration/test-payloads/12-sns-wf-execution-role-override.json](tests/9999-full-integration/test-payloads/12-sns-wf-execution-role-override.json)

## Troubleshooting

**Variable not found:** Check that output exists in mock-infra/outputs.tf, is added to base-infra/main.tf locals.test_shared_base, and mock-infra is deployed.

**Workflow not deploying:** Check that workflow directory name matches `name` in definition.yaml and `workflow_definitions_dir` in test.tfvars is correct.

**Task config not applied:** Verify variable names match exactly between definition.yaml and test.tfvars, using pattern `${workflow-name.task-name.variable_name}`.
