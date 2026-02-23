# Integration Testing for cirrus-processing

Integration testing framework for the cirrus-processing Terraform modules. Validates simple pass/fail resource deployment, module interoperability, and end-to-end workflow execution using actual Cirrus infrastructure.

## Architecture

The test suite deploys the [Cirrus core module](https://github.com/Element84/filmdrop-aws-tf-modules/tree/v3.0.0/modules/cirrus) from Element84/filmdrop-aws-tf-modules and layers test-specific resources on top. Tests use the root module for this repository to validate the same orchestration logic that normal module invocation would entail.

There are three primary test types:

- `0000-smoke-tests` provides quick validation of end-to-end EC2 Batch functionality
- `<everything in between>` - tests that focus on specific functionality, like deploying compute in a public subnet or deploying a single component instance
- `9999-full-integration` test uses a deploy-once, test-many approach: all compute environments, feeders, and workflows are deployed simultaneously, then tested via multiple payloads without redeployment

### Directory Structure

```
integration-testing/
├── run-test.sh              # Test orchestration script
├── base.tfvars.example      # Example environment-level configuration
├── base.tfvars              # User-populated environment-level configuration
├── vpc-data/                # VPC auto-discovery module (Control Tower convention)
├── base-infra/              # Test orchestration wrapper (wraps root module)
├── mock-infra/              # Test infrastructure (Cirrus core + test resources)
│   └── src/                 # Test artifacts (Lambda code, Docker images)
├── tests/                   # Test definitions
│   └── <test-name>/
│       ├── test.tfvars      # Test-specific variables
│       ├── test-payloads/   # JSON payloads to submit (can be empty)
│       ├── compute/         # Compute definitions
│       ├── feeders/         # Feeder definitions
│       └── workflows/       # Workflow definitions
└── tmp/                     # Cached outputs (gitignored)
    ├── mock-infra/          # Mock infrastructure cached outputs
    └── <test-name>/         # Per-test cached outputs
```

### State Management

Terraform state is stored in S3 with isolated state per deployment:

- **Mock infrastructure state:** `s3://<bucket>/<prefix>/mock-infra/terraform.tfstate`
- **Per-test state:** `s3://<bucket>/<prefix>/<test-name>/terraform.tfstate`

State is passed via `--state-bucket` (required) and `--state-key-prefix` (defaults to `cirrus-processing`). This ensures state survives CI failures so orphaned resources can be cleaned up by re-running with the same backend config.

Cached outputs are stored locally under `tmp/` for fast access during test execution.

### VPC Auto-Discovery

VPC configuration (VPC ID, subnets, security groups) is **optional** in `base.tfvars`. When omitted, both mock-infra and base-infra use the `vpc-data` module to auto-discover values from a Control Tower VPC (`aws-controltower-VPC` tag, private subnets, default security group). Explicit values in `base.tfvars` always take precedence.

### Variable Layering

1. `base.tfvars` - Environment configuration (resource prefix, cirrus settings, optional VPC overrides). Populated by the user using `base.tfvars.example` as the guide.
2. `test.tfvars` - Test-specific configuration (enable flags, module variables)
3. Mock infrastructure outputs - Auto-injected via remote state (Cirrus resources, test buckets, SNS topics, Docker images)

## Quick Start

### Setting AWS Credentials

Set via flags (takes precedence):

```bash
./run-test.sh --profile your-profile --region us-west-2 --state-bucket my-tf-state <command>
```

Or environment variables:

```bash
export AWS_PROFILE=your-profile
export AWS_DEFAULT_REGION=us-west-2
./run-test.sh --state-bucket my-tf-state <command>
```

### Deploy Infrastructure Dependencies

```bash
cd integration-testing
./run-test.sh --state-bucket <bucket> --profile <profile> --region <region> --deploy-deps
```

Deploys:

- Cirrus core infrastructure (Step Functions, SQS, DynamoDB, S3, SNS)
- Supplementary test resources (S3 trigger bucket, SNS topic, EventBridge completion tracking)
- Docker images (ECR)

### Run a Test

```bash
# List tests
./run-test.sh --list

# Plan only
./run-test.sh --state-bucket <bucket> --profile <profile> --region <region> 0000-smoke-tests --plan

# Deploy test infrastructure
./run-test.sh --state-bucket <bucket> --profile <profile> --region <region> 0000-smoke-tests --deploy

# Submit payloads to deployed infrastructure
./run-test.sh --state-bucket <bucket> --profile <profile> --region <region> 0000-smoke-tests --submit

# Full test (deploy + submit + poll for completions)
./run-test.sh --state-bucket <bucket> --profile <profile> --region <region> 0000-smoke-tests

# Destroy test infrastructure
./run-test.sh --state-bucket <bucket> --profile <profile> --region <region> 0000-smoke-tests --destroy
```

Each test run generates a unique Test Run ID that is injected into all payloads and used to validate message attribution throughout execution. Run `--destroy` after testing to clean up test infrastructure.

### Destroy Infrastructure Dependencies

```bash
./run-test.sh --state-bucket <bucket> --profile <profile> --region <region> --destroy-deps
```

### CI Mode

For automated environments:

```bash
./run-test.sh --ci --state-bucket <bucket> --deploy-deps
./run-test.sh --ci --state-bucket <bucket> 9999-full-integration
./run-test.sh --ci --state-bucket <bucket> 9999-full-integration --destroy
./run-test.sh --ci --state-bucket <bucket> --destroy-deps
```

Auto-approves Terraform operations and disables color output.

### Manual Recovery

If a CI run or local test fails and leaves resources deployed, you can recover using the same S3 state:

```bash
# Destroy test resources from a failed run
./run-test.sh --state-bucket <bucket> --state-key-prefix cirrus-processing --profile <profile> --region <region> 9999-full-integration --destroy

# Destroy mock infrastructure dependencies
./run-test.sh --state-bucket <bucket> --state-key-prefix cirrus-processing --profile <profile> --region <region> --destroy-deps
```

The state files persist in S3 so `terraform destroy` can reference the exact resources that were created.

## Test Execution

### Pass / Fail Deployments

Tests *without* payloads simply validate whether the configuration can be successfully deployed and torn down.

### End-to-End Flow

Tests *with* payloads validate complete pipelines from trigger to completion:

1. **Infrastructure deployment:** Compute environments, workflows, and feeders deployed via Terraform per test
2. **Payload submission:** JSON payloads submitted to S3 buckets or SNS topics
3. **Trigger activation:** S3/SNS events invoke feeder Lambda functions
4. **Workflow execution:** Feeders submit to Cirrus process queue, triggering Cirrus workflows with Batch/Lambda tasks
5. **Completion tracking:** EventBridge captures state machine execution status, SQS receives completion events, and this script polls before validating results (checking DLQs along the way)

Each payload is tracked with a unique Test Run ID to prevent counting stale messages from previous runs.

### Test Coverage

**Compute environments:**

- EC2 (on-demand, spot, launch template configurations, fair share scheduling)
- Fargate (on-demand, spot)

**Task types:**

- Batch tasks (execution role override, retry strategies, timeouts, ECR tag resolution)
- Lambda tasks (VPC enabled/disabled, concurrency controls, architecture variants, ECR deployment)

**Workflow patterns:**

- Sequential execution (Batch-only, Lambda-only, mixed task types)
- Parallel execution
- Multi-compute workflows (different compute types in single workflow)
- Passthrough workflows (zero tasks)

**Feeder triggers:**

- S3 events (prefix/suffix filtering)
- SNS events (message filtering)
- Concurrency controls (provisioned/reserved)

## Adding Tests

See [ADDING_TESTS.md](ADDING_TESTS.md) for detailed instructions.
