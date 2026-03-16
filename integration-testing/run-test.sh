#!/usr/bin/env bash
# =============================================================================
# Integration Test Runner for cirrus-processing
# =============================================================================
#
# Orchestrates the full lifecycle of integration tests for the
# cirrus-processing Terraform modules: deploying mock infrastructure
# (Cirrus core + test resources), provisioning per-test compute/feeder/
# workflow resources via the repository's root module, submitting JSON
# payloads to trigger end-to-end pipelines, polling for workflow
# completions, inspecting DLQs for failures, and tearing everything down.
#
# Terraform state is persisted in S3 with isolated keys per deployment
# (<prefix>/mock-infra/ and <prefix>/<test-name>/), so orphaned resources
# from failed runs can always be cleaned up by re-running with the same
# backend configuration.
#
# Dependencies:
#   - terraform  (>= 1.x)
#   - aws cli    (v2)
#   - jq
#   - bash       (>= 4.x)
#
# Environment:
#   AWS credentials are resolved via --profile/--region flags (which set
#   AWS_PROFILE and AWS_DEFAULT_REGION) or the usual AWS environment
#   variables.  In CI mode (--ci), Terraform operations are auto-approved
#   and color output is disabled; stdout/stderr from terraform commands is
#   suppressed and uploaded to S3 on failure.
#
# Directory layout expected by this script:
#   integration-testing/
#   ├── run-test.sh            # This script
#   ├── base.tfvars            # Shared environment-level configuration
#   ├── vpc-data/              # Optional VPC auto-discovery (Control Tower)
#   ├── base-infra/            # Terraform wrapper invoking the root module
#   ├── mock-infra/            # Cirrus core + supplementary test resources
#   │   └── src/               # Test artifacts (Lambda zips, Docker images)
#   ├── tests/                 # Test definitions
#   │   └── <test-name>/
#   │       ├── test.tfvars    # Test-specific variables
#   │       ├── test-payloads/ # JSON payloads (feeder-route: s3|sns)
#   │       ├── compute/       # Compute definition YAMLs
#   │       ├── feeders/       # Feeder definition YAMLs
#   │       └── workflows/     # Workflow definition YAMLs
#   └── tmp/                   # Cached terraform outputs (gitignored)
#
# Variable layering (in order of precedence):
#   1. base.tfvars        – environment config (prefix, cirrus settings, VPC)
#   2. test.tfvars        – per-test flags and module variables
#   3. mock-infra outputs – auto-injected via terraform_remote_state
#
# Test execution flow:
#   1. Deploy mock infrastructure   (--deploy-deps)
#   2. Deploy test resources         (<test> --deploy  or  <test>)
#   3. Submit payloads               (S3/SNS triggers invoke feeders)
#   4. Poll completion queue         (EventBridge → SQS, with DLQ checks)
#   5. Destroy test resources        (<test> --destroy)
#   6. Destroy mock infrastructure   (--destroy-deps)
#
#   Each payload is tagged with a unique Test Run ID to prevent stale
#   message attribution across runs.
#
# Usage:
#   ./run-test.sh [options] --deploy-deps             Deploy mock infra
#   ./run-test.sh [options] --destroy-deps            Destroy mock infra
#   ./run-test.sh [options] <test-name>               Full run (deploy+submit+poll)
#   ./run-test.sh [options] <test-name> --plan        Plan only
#   ./run-test.sh [options] <test-name> --deploy      Deploy without submitting
#   ./run-test.sh [options] <test-name> --submit      Submit payloads (infra must exist)
#   ./run-test.sh [options] <test-name> --destroy     Destroy test resources
#   ./run-test.sh --list                              List available tests
#   ./run-test.sh --help                              Show full help text
#
# Options:
#   --state-bucket <name>        S3 bucket for Terraform state (required)
#   --state-key-prefix <prefix>  S3 key prefix (default: cirrus-processing)
#   --state-region <region>      Region of state bucket (default: --region)
#   --profile <name>             Set AWS_PROFILE
#   --region <region>            Set AWS_DEFAULT_REGION
#   --ci                         Non-interactive mode (auto-approve, no color)
#
# Examples:
#   # One-shot smoke test
#   ./run-test.sh --state-bucket my-bucket --profile dev --region us-west-2 \
#       --deploy-deps
#   ./run-test.sh --state-bucket my-bucket 0000-smoke-tests
#   ./run-test.sh --state-bucket my-bucket 0000-smoke-tests --destroy
#   ./run-test.sh --state-bucket my-bucket --destroy-deps
#
#   # CI pipeline
#   ./run-test.sh --ci --state-bucket my-bucket --deploy-deps
#   ./run-test.sh --ci --state-bucket my-bucket 9999-full-integration
#   ./run-test.sh --ci --state-bucket my-bucket 9999-full-integration --destroy
#   ./run-test.sh --ci --state-bucket my-bucket --destroy-deps
#
# =============================================================================

set -euo pipefail

# Script directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Directories
MOCK_INFRA_DIR="$SCRIPT_DIR/mock-infra"
TMP_DIR="$SCRIPT_DIR/tmp"
BASE_INFRA_DIR="$SCRIPT_DIR/base-infra"
TESTS_DIR="$SCRIPT_DIR/tests"

# CI Mode (non-interactive)
CI_MODE=false

# S3 State Backend Configuration
STATE_BUCKET=""
STATE_KEY_PREFIX="cirrus-processing"
STATE_REGION=""

# Test Run Tracking (populated during test execution)
TEST_RUN_ID=""
TEST_START_TIME=""
TEST_START_EPOCH=""

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# =============================================================================
# Logging Functions
# =============================================================================

log_info() {
    echo -e "${BLUE}[ INFO ]${NC} $*"
}

log_success() {
    echo -e "${GREEN}[ PASS ]${NC} $*"
}

log_warn() {
    echo -e "${YELLOW}[ WARN ]${NC} $*"
}

log_error() {
    echo -e "${RED}[ FAIL ]${NC} $*"
}

# Log infrastructure details (URLs, ARNs, paths). Suppressed in CI mode
# to prevent sensitive information from appearing in public workflow logs.
log_detail() {
    if [[ "$CI_MODE" != "true" ]]; then
        log_info "$@"
    fi
}

# Run a command, suppressing stdout/stderr in CI mode to prevent
# sensitive infrastructure details from appearing in public logs.
# On failure, logs are uploaded to the S3 state bucket so they can be
# retrieved for debugging.
run_quiet() {
    if [[ "$CI_MODE" == "true" ]]; then
        local log_file="${TMP_DIR}/terraform-$(date +%s%N).log"
        mkdir -p "$TMP_DIR"
        if ! "$@" > "$log_file" 2>&1; then
            if aws s3 cp "$log_file" \
                "s3://${STATE_BUCKET}/${STATE_KEY_PREFIX}/logs/$(basename "$log_file")" \
                > /dev/null 2>&1; then
                log_error "Command failed: $*. Logs: s3://${STATE_BUCKET}/${STATE_KEY_PREFIX}/logs/$(basename "$log_file")"
            else
                log_error "Command failed: $*. Log upload also failed."
            fi
            rm -f "$log_file"
            return 1
        fi
        rm -f "$log_file"
    else
        "$@"
    fi
}

# =============================================================================
# S3 Backend Helpers
# =============================================================================

# Initialize Terraform with S3 backend for mock-infra
init_mock_infra_backend() {
    terraform init -reconfigure \
        -backend-config="bucket=${STATE_BUCKET}" \
        -backend-config="key=${STATE_KEY_PREFIX}/mock-infra/terraform.tfstate" \
        -backend-config="region=${STATE_REGION}"
}

# Initialize Terraform with S3 backend for a test
init_test_backend() {
    local test_name="$1"
    terraform init -reconfigure \
        -backend-config="bucket=${STATE_BUCKET}" \
        -backend-config="key=${STATE_KEY_PREFIX}/${test_name}/terraform.tfstate" \
        -backend-config="region=${STATE_REGION}"
}

# Cache terraform outputs to a local JSON file for fast access
cache_outputs() {
    local output_file="$1"
    mkdir -p "$(dirname "$output_file")"
    terraform output -json > "$output_file"
}

# Read a value from cached mock-infra outputs
# Usage: read_mock_output '.sns_trigger.value.topic_arn // empty'
read_mock_output() {
    local jq_filter="$1"
    jq -r "$jq_filter" "$TMP_DIR/mock-infra/outputs.json" 2>/dev/null
}

# Read a value from cached test outputs
# Usage: read_test_output <test-name> '.feeders.value // {}'
read_test_output() {
    local test_name="$1"
    local jq_filter="$2"
    jq -r "$jq_filter" "$TMP_DIR/$test_name/outputs.json" 2>/dev/null
}

# Validate that --state-bucket was provided
validate_state_config() {
    if [[ -z "$STATE_BUCKET" ]]; then
        log_error "--state-bucket is required"
        log_info "Provide the S3 bucket name for Terraform state storage."
        log_info ""
        log_info "Example: $0 --state-bucket my-tf-state-bucket --deploy-deps"
        exit 1
    fi

    # Default state region to AWS_DEFAULT_REGION if not explicitly set
    if [[ -z "$STATE_REGION" ]]; then
        STATE_REGION="${AWS_DEFAULT_REGION:-${AWS_REGION:-}}"
        if [[ -z "$STATE_REGION" ]]; then
            log_error "--state-region is required (or set --region / AWS_DEFAULT_REGION)"
            exit 1
        fi
    fi
}

# =============================================================================
# DLQ Inspection Helper
# =============================================================================

inspect_dlq_failure() {
    local queue_url="$1"
    local dlq_name="$2"

    log_detail "Reading message from $queue_url..."

    # Receive first message from DLQ
    local message
    message=$(aws sqs receive-message \
        --queue-url "$queue_url" \
        --max-number-of-messages 1 \
        --output json 2>/dev/null)

    if [[ -n "$message" ]] && echo "$message" | jq -e '.Messages[0]' > /dev/null 2>&1; then
        local message_body receipt_handle
        message_body=$(echo "$message" | jq -r '.Messages[0].Body')
        receipt_handle=$(echo "$message" | jq -r '.Messages[0].ReceiptHandle')

        # Skip S3 test events (sent automatically when bucket notifications are configured)
        local s3_event
        s3_event=$(echo "$message_body" | jq -r '.Event // empty' 2>/dev/null)
        if [[ "$s3_event" == "s3:TestEvent" ]]; then
            log_warn "Ignoring S3 test event in $dlq_name (sent by S3 to verify notification config)"
            aws sqs delete-message \
                --queue-url "$queue_url" \
                --receipt-handle "$receipt_handle" \
                --output json > /dev/null 2>&1
            return 1
        fi

        log_error "Failure detected in DLQ: $dlq_name"

        # Try to extract payload identifiers from both formats
        local workflow feeder description test_run_id

        # Try Cirrus format (direct payload) - check both top-level and process array
        workflow=$(echo "$message_body" | jq -r '.workflow // .process[0].workflow // empty' 2>/dev/null)
        feeder=$(echo "$message_body" | jq -r '.feeder // .process[0].feeder // empty' 2>/dev/null)
        description=$(echo "$message_body" | jq -r '.description // .process[0].description // empty' 2>/dev/null)
        test_run_id=$(echo "$message_body" | jq -r '.test_run_id // .process[0].test_run_id // empty' 2>/dev/null)

        # Try SNS format (payload wrapped in Message field)
        if [[ -z "$workflow" ]]; then
            local inner_payload
            inner_payload=$(echo "$message_body" | jq -r '.Message // empty' 2>/dev/null)
            if [[ -n "$inner_payload" ]]; then
                workflow=$(echo "$inner_payload" | jq -r '.workflow // .process[0].workflow // empty' 2>/dev/null)
                feeder=$(echo "$inner_payload" | jq -r '.feeder // .process[0].feeder // empty' 2>/dev/null)
                description=$(echo "$inner_payload" | jq -r '.description // .process[0].description // empty' 2>/dev/null)
                test_run_id=$(echo "$inner_payload" | jq -r '.test_run_id // .process[0].test_run_id // empty' 2>/dev/null)
            fi
        fi

        # Display extracted identifiers
        if [[ -n "$workflow" ]] || [[ -n "$feeder" ]] || [[ -n "$description" ]] || [[ -n "$test_run_id" ]]; then
            log_error "Failed payload identifiers:"
            [[ -n "$workflow" ]] && log_error "  workflow: $workflow"
            [[ -n "$feeder" ]] && log_error "  feeder: $feeder"
            [[ -n "$description" ]] && log_error "  description: $description"
            [[ -n "$test_run_id" ]] && log_error "  test_run_id: $test_run_id"
        fi

        # Validate test_run_id matches current test run
        if [[ -n "$test_run_id" ]] && [[ -n "$TEST_RUN_ID" ]]; then
            if [[ "$test_run_id" != "$TEST_RUN_ID" ]]; then
                log_warn "  •  Test Run ID MISMATCH!"
                log_warn "     Expected: $TEST_RUN_ID"
                log_warn "     Found:    $test_run_id"
                log_warn "     This message may be from a previous test run"
            else
                log_info "  ✓ Test Run ID validated: matches current test run"
            fi
        elif [[ -z "$test_run_id" ]]; then
            log_warn "  •  No test_run_id found in message (legacy payload?)"
        fi

        # Show message preview (suppressed in CI to avoid leaking infrastructure details)
        if [[ "$CI_MODE" != "true" ]]; then
            log_error "Message preview (first 500 chars):"
            echo "$message_body" | head -c 500
            echo ""
        fi

        # Delete the message to prevent counting it again in future cycles
        aws sqs delete-message \
            --queue-url "$queue_url" \
            --receipt-handle "$receipt_handle" \
            --output json > /dev/null 2>&1

        # Return success to indicate failure was found and logged
        return 0
    else
        log_warn "Could not retrieve message from DLQ"
        return 1
    fi
}
# =============================================================================
# Dependency Management
# =============================================================================

deploy_dependencies() {
    log_info "Deploying mock infrastructure dependencies..."

    # Create tmp directory structure
    mkdir -p "$TMP_DIR/mock-infra"

    # Change to mock-infra directory
    cd "$MOCK_INFRA_DIR"

    # Check if base.tfvars exists
    if [[ ! -f "$SCRIPT_DIR/base.tfvars" ]]; then
        log_error "base.tfvars not found at $SCRIPT_DIR/base.tfvars"
        log_error "This file should be checked into the repository."
        exit 1
    fi

    # Build terraform flags based on CI mode
    local tf_flags=()
    if [[ "$CI_MODE" == "true" ]]; then
        tf_flags+=("-auto-approve" "-no-color")
    fi

    # Initialize Terraform with S3 backend (init output is safe to display)
    log_info "Initializing Terraform for mock-infra..."
    init_mock_infra_backend

    # Apply with base.tfvars
    log_info "Applying mock infrastructure..."
    run_quiet terraform apply \
        -compact-warnings \
        ${tf_flags[@]+"${tf_flags[@]}"} \
        -var-file="$SCRIPT_DIR/base.tfvars"

    log_success "Mock infrastructure deployed successfully!"
    log_detail "State: s3://${STATE_BUCKET}/${STATE_KEY_PREFIX}/mock-infra/terraform.tfstate"

    # Cache outputs for later use by the script
    log_info "Caching outputs..."
    run_quiet cache_outputs "$TMP_DIR/mock-infra/outputs.json"

    # Display key outputs
    if [[ "$CI_MODE" != "true" ]]; then
        log_info "Key outputs:"
        terraform output
    fi
}

destroy_dependencies() {
    log_info "Destroying mock infrastructure dependencies..."

    # Change to mock-infra directory
    cd "$MOCK_INFRA_DIR"

    # Check if base.tfvars exists
    if [[ ! -f "$SCRIPT_DIR/base.tfvars" ]]; then
        log_error "base.tfvars not found at $SCRIPT_DIR/base.tfvars"
        log_error "This file should be checked into the repository."
        exit 1
    fi

    # Build terraform flags based on CI mode
    local tf_flags=()
    if [[ "$CI_MODE" == "true" ]]; then
        tf_flags+=("-auto-approve" "-no-color")
    fi

    # Initialize with S3 backend (init output is safe to display)
    log_info "Initializing Terraform for destroy..."
    init_mock_infra_backend

    # Destroy with base.tfvars
    log_info "Destroying mock infrastructure..."
    run_quiet terraform destroy \
        -compact-warnings \
        ${tf_flags[@]+"${tf_flags[@]}"} \
        -var-file="$SCRIPT_DIR/base.tfvars"

    log_success "Mock infrastructure destroyed successfully!"

    # Clean up local cached outputs
    log_info "Cleaning up local cache..."
    rm -rf "$TMP_DIR/mock-infra"
}

# =============================================================================
# Help Text
# =============================================================================

show_help() {
    cat << EOF
Integration Test Runner for cirrus-processing

Usage:
    $0 [options] --deploy-deps            Deploy mock infrastructure
    $0 [options] --destroy-deps           Destroy mock infrastructure
    $0 [options] <test-name>              Run full test (deploy + submit + poll)
    $0 [options] <test-name> --plan       Plan test infrastructure only
    $0 [options] <test-name> --deploy     Deploy test infrastructure only
    $0 [options] <test-name> --submit     Submit payloads and poll (requires deployed infra)
    $0 [options] <test-name> --destroy    Destroy test resources
    $0 --list                             List available tests
    $0 --help                             Show this help message

Options:
    --state-bucket <name>       S3 bucket for Terraform state (required)
    --state-key-prefix <prefix> S3 key prefix for state files (default: cirrus-processing)
    --state-region <region>     AWS region of the state bucket (default: --region value)
    --profile <name>            Set AWS_PROFILE
    --region <region>           Set AWS_DEFAULT_REGION
    --ci                        Run in CI mode (non-interactive, auto-approve, no colors)

Workflow:
    1. Deploy dependencies:       $0 --state-bucket <bucket> --deploy-deps
    2. Deploy test infrastructure: $0 --state-bucket <bucket> <test-name> --deploy
    3. Submit test payloads:       $0 --state-bucket <bucket> <test-name> --submit
    4. Cleanup:                    $0 --state-bucket <bucket> <test-name> --destroy
    5. Cleanup dependencies:       $0 --state-bucket <bucket> --destroy-deps

Examples:
    # List available tests
    $0 --list

    # Deploy mock infrastructure (required once before running tests)
    $0 --state-bucket my-tf-state --deploy-deps

    # Deploy with custom AWS profile and region
    $0 --state-bucket my-tf-state --profile infra-dev --region us-west-2 --deploy-deps

    # Deploy in CI mode (non-interactive, auto-approve)
    $0 --ci --state-bucket my-tf-state --deploy-deps

    # Plan test changes without applying
    $0 --state-bucket my-tf-state 0000-smoke-tests --plan

    # Deploy test infrastructure without submitting payloads
    $0 --state-bucket my-tf-state 0000-smoke-tests --deploy

    # Submit payloads to already-deployed test infrastructure
    $0 --state-bucket my-tf-state 0000-smoke-tests --submit

    # Run full test (deploy + submit + poll) - DEFAULT
    $0 --state-bucket my-tf-state 0000-smoke-tests

    # Run full test in CI mode
    $0 --ci --state-bucket my-tf-state 0000-smoke-tests

    # Apply test infrastructure with custom profile and region
    $0 --state-bucket my-tf-state --profile infra-dev --region us-east-1 0000-smoke-tests

    # Destroy test resources
    $0 --state-bucket my-tf-state 0000-smoke-tests --destroy

    # Destroy mock infrastructure (cleanup)
    $0 --state-bucket my-tf-state --destroy-deps

    # Manual recovery after a failed CI run
    $0 --state-bucket my-tf-state --state-key-prefix cirrus-processing 9999-full-integration --destroy
    $0 --state-bucket my-tf-state --state-key-prefix cirrus-processing --destroy-deps

EOF
}

# =============================================================================
# Test Execution Functions
# =============================================================================

list_tests() {
    log_info "Available tests:"

    if [[ ! -d "$TESTS_DIR" ]]; then
        log_warn "Tests directory not found: $TESTS_DIR"
        return 1
    fi

    local test_count=0
    while IFS= read -r test_dir; do
        local test_name=$(basename "$test_dir")
        # Skip hidden directories and verify test.tfvars exists
        if [[ ! "$test_name" =~ ^\. ]] && [[ -f "$test_dir/test.tfvars" ]]; then
            echo "  - $test_name"
            test_count=$((test_count + 1))

            # List payloads for this test
            local payloads_dir="$test_dir/test-payloads"
            if [[ -d "$payloads_dir" ]]; then
                local payload_files=()
                while IFS= read -r -d '' file; do
                    payload_files+=($(basename "$file"))
                done < <(find "$payloads_dir" -maxdepth 1 -name "*.json" -type f -print0 | sort -z)

                if [[ ${#payload_files[@]} -gt 0 ]]; then
                    echo "    Payloads (${#payload_files[@]}):"
                    for payload in "${payload_files[@]}"; do
                        echo "      • $payload"
                    done
                else
                    echo -e "    ${YELLOW} • No payload files${NC}"
                fi
            else
                echo -e "    ${YELLOW} • No test-payloads directory${NC}"
            fi
            echo ""
        fi
    done < <(find "$TESTS_DIR" -mindepth 1 -maxdepth 1 -type d | sort)

    if [[ $test_count -eq 0 ]]; then
        log_warn "  (no valid tests found)"
        return 1
    fi

    log_info "Total: $test_count test(s)"
    return 0
}

validate_test_exists() {
    local test_name="$1"
    local test_dir="$TESTS_DIR/$test_name"

    if [[ ! -d "$test_dir" ]]; then
        log_error "Test directory not found: $test_dir"
        list_tests
        exit 1
    fi

    if [[ ! -f "$test_dir/test.tfvars" ]]; then
        log_error "Missing test.tfvars in: $test_dir"
        exit 1
    fi
}

validate_mock_infra_deployed() {
    if [[ ! -f "$TMP_DIR/mock-infra/outputs.json" ]]; then
        log_error "Mock infrastructure not deployed (no cached outputs found)."
        log_info "Run './run-test.sh --state-bucket <bucket> --deploy-deps' first."
        exit 1
    fi
}

setup_test_environment() {
    local test_name="$1"
    local test_tmp_dir="$TMP_DIR/$test_name"

    log_info "Setting up test environment for: $test_name"

    # Create test tmp directory for cached outputs
    mkdir -p "$test_tmp_dir"

    log_success "Test environment ready: $test_tmp_dir"
}

run_terraform() {
    local test_name="$1"
    local action="$2"  # plan, apply, or destroy
    local test_tmp_dir="$TMP_DIR/$test_name"

    # Change to base-infra directory (where module paths are correct)
    cd "$BASE_INFRA_DIR"

    # Initialize Terraform with S3 backend for this test (init output is safe to display)
    log_info "Initializing Terraform for test: $test_name"
    init_test_backend "$test_name"

    # Build var-file arguments (include state config for terraform_remote_state)
    local var_files=(
        "-var-file=$SCRIPT_DIR/base.tfvars"
        "-var-file=$TESTS_DIR/$test_name/test.tfvars"
        "-var=state_bucket=${STATE_BUCKET}"
        "-var=state_key_prefix=${STATE_KEY_PREFIX}"
        "-var=state_region=${STATE_REGION}"
    )

    # Build terraform flags based on CI mode
    local tf_flags=()
    if [[ "$CI_MODE" == "true" ]]; then
        tf_flags+=("-auto-approve" "-no-color")
    fi

    case "$action" in
        plan)
            log_info "Running terraform plan..."
            run_quiet terraform plan -compact-warnings "${var_files[@]}"
            ;;
        apply)
            log_info "Running terraform apply..."
            run_quiet terraform apply -compact-warnings ${tf_flags[@]+"${tf_flags[@]}"} "${var_files[@]}"
            log_success "Test infrastructure deployed: $test_name"

            # Cache outputs for later use
            log_info "Caching outputs..."
            run_quiet cache_outputs "$TMP_DIR/$test_name/outputs.json"
            ;;
        destroy)
            log_info "Running terraform destroy..."
            run_quiet terraform destroy -compact-warnings ${tf_flags[@]+"${tf_flags[@]}"} "${var_files[@]}"
            log_success "Test infrastructure destroyed: $test_name"
            # Clean up local cached outputs
            log_info "Cleaning up local cache..."
            rm -rf "$test_tmp_dir"
            ;;
    esac
}

submit_payloads() {
    local test_name="$1"
    local payloads_dir="$TESTS_DIR/$test_name/test-payloads"

    # Generate unique Test Run ID
    TEST_RUN_ID="${test_name}-$(date +%s)-$$"
    TEST_START_TIME=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    TEST_START_EPOCH=$(date +%s)

    log_info "Submitting test payloads for: $test_name"
    log_info "Test Run ID: $TEST_RUN_ID"
    log_info "Test Start Time: $TEST_START_TIME (epoch: $TEST_START_EPOCH)"

    # Check if payloads directory exists
    if [[ ! -d "$payloads_dir" ]]; then
        log_error "Payloads directory not found: $payloads_dir"
        exit 1
    fi

    # Find all JSON files in payloads directory
    local payload_files=()
    while IFS= read -r -d '' file; do
        payload_files+=("$file")
    done < <(find "$payloads_dir" -maxdepth 1 -name "*.json" -type f -print0 | sort -z)

    if [[ ${#payload_files[@]} -eq 0 ]]; then
        log_warn "No JSON payload files found in: $payloads_dir. Skipping submission."
        SUBMITTED_PAYLOAD_COUNT=0
        return 0
    fi

    log_info "Found ${#payload_files[@]} payload file(s) to submit"

    # Get mock-infra outputs from cached JSON
    local sns_arn s3_bucket
    sns_arn=$(read_mock_output '.sns_trigger.value.topic_arn // empty')
    s3_bucket=$(read_mock_output '.s3_trigger.value.bucket_name // empty')

    # Purge all queues before starting test to ensure clean state
    log_info "Purging queues to ensure clean test environment..."
    local completion_queue_url cirrus_process_dlq_url
    completion_queue_url=$(read_mock_output '.completion_queue.value.url // empty')
    cirrus_process_dlq_url=$(read_mock_output '.cirrus_process_dlq_url.value // empty')

    # Purge completion queue
    if [[ -n "$completion_queue_url" ]]; then
        aws sqs purge-queue --queue-url "$completion_queue_url" 2>/dev/null || log_warn "Could not purge completion queue"
    fi

    # Purge Cirrus process DLQ
    if [[ -n "$cirrus_process_dlq_url" ]]; then
        aws sqs purge-queue --queue-url "$cirrus_process_dlq_url" 2>/dev/null || log_warn "Could not purge Cirrus process DLQ"
    fi

    # Purge feeder DLQs
    local feeders_json
    feeders_json=$(read_test_output "$test_name" '.feeders.value // {}')

    if [[ "$feeders_json" != "{}" ]] && [[ -n "$feeders_json" ]]; then
        while IFS='|' read -r feeder_name dlq_url; do
            if [[ -n "$dlq_url" ]] && [[ "$dlq_url" != "null" ]]; then
                aws sqs purge-queue --queue-url "$dlq_url" 2>/dev/null || log_warn "Could not purge feeder DLQ: $feeder_name"
            fi
        done < <(echo "$feeders_json" | jq -r 'to_entries[] | "\(.key)|\(.value.sqs_dlq_url)"')
    fi

    log_success "Queues purged - starting fresh test run"

    # Submit each payload
    local submitted_count=0
    for payload_file in "${payload_files[@]}"; do
        local payload_name=$(basename "$payload_file")
        log_info "Submitting payload: $payload_name"

        # Parse feeder-route from payload
        local feeder_route
        feeder_route=$(jq -r '.["feeder-route"] // empty' "$payload_file")

        if [[ -z "$feeder_route" ]]; then
            log_error "No 'feeder-route' field found in payload: $payload_name"
            exit 1
        fi

        log_info "  Feeder route: $feeder_route"

        # Create temporary payload with test_run_id injected
        local temp_payload=$(mktemp)
        jq --arg id "$TEST_RUN_ID" '. + {"test_run_id": $id}' "$payload_file" > "$temp_payload"

        case "$feeder_route" in
            sns)
                if [[ -z "$sns_arn" ]]; then
                    log_error "Failed to get SNS topic ARN from mock-infra outputs"
                    rm -f "$temp_payload"
                    exit 1
                fi

                # Publish to SNS with injected test_run_id
                if aws sns publish \
                    --topic-arn "$sns_arn" \
                    --message file://"$temp_payload" \
                    --output json > /dev/null; then
                    log_success "  Payload $payload_name published to SNS (test_run_id: $TEST_RUN_ID)"
                    submitted_count=$((submitted_count + 1))
                else
                    log_error "Failed to publish payload to SNS: $payload_name"
                    rm -f "$temp_payload"
                    exit 1
                fi
                ;;

            s3)
                if [[ -z "$s3_bucket" ]]; then
                    log_error "Failed to get S3 bucket name from mock-infra outputs"
                    rm -f "$temp_payload"
                    exit 1
                fi

                # Generate unique S3 key with nanosecond precision
                local s3_key="test-payloads/$(date +%s%N)-${payload_name}"

                # Upload to S3 with injected test_run_id
                # Use explicit region endpoint to avoid DNS resolution issues with virtual-hosted-style URLs
                local s3_region="${AWS_REGION:-${AWS_DEFAULT_REGION:-us-east-1}}"
                if aws s3 cp "$temp_payload" "s3://${s3_bucket}/${s3_key}" --endpoint-url "https://s3.${s3_region}.amazonaws.com" > /dev/null 2>&1; then
                    log_success "  Payload $payload_name uploaded to S3 (test_run_id: $TEST_RUN_ID)"
                    submitted_count=$((submitted_count + 1))
                else
                    log_error "Failed to upload payload to S3: $payload_name"
                    rm -f "$temp_payload"
                    exit 1
                fi
                ;;

            *)
                log_error "Unknown feeder-route: $feeder_route (expected 'sns' or 's3')"
                rm -f "$temp_payload"
                exit 1
                ;;
        esac

        # Clean up temporary payload file
        rm -f "$temp_payload"
    done

    log_success "Successfully submitted $submitted_count payload(s)"

    # Store count in global variable instead of return code
    SUBMITTED_PAYLOAD_COUNT=$submitted_count
}

poll_completions() {
    local test_name="$1"
    local expected_count="$2"
    local timeout_seconds=600
    local wait_time=20         # SQS long-poll wait time (built into receive-message)
    local sleep_time=3         # Additional sleep between cycles for DLQ checks
    local cycle_time=$((wait_time + sleep_time))  # Total time per cycle
    local elapsed=0
    local max_cycles=$((timeout_seconds / cycle_time))

    log_info "Polling for $expected_count workflow completion(s) (timeout: ${timeout_seconds}s)..."
    log_info "Test Run ID: $TEST_RUN_ID"
    log_info "Test Start Time: $TEST_START_TIME (epoch: $TEST_START_EPOCH)"

    # Get queue URLs from cached mock-infra outputs
    local completion_queue_url cirrus_process_dlq_url
    completion_queue_url=$(read_mock_output '.completion_queue.value.url // empty')
    cirrus_process_dlq_url=$(read_mock_output '.cirrus_process_dlq_url.value // empty')

    if [[ -z "$completion_queue_url" ]]; then
        log_error "Failed to get completion queue URL from mock-infra outputs"
        exit 1
    fi

    # Get feeder DLQ URLs from cached test outputs (if any feeders deployed)
    local feeder_dlq_urls=()
    local feeders_json
    feeders_json=$(read_test_output "$test_name" '.feeders.value // {}')

    if [[ "$feeders_json" != "{}" ]] && [[ -n "$feeders_json" ]]; then
        while IFS='|' read -r feeder_name dlq_url; do
            if [[ -n "$dlq_url" ]] && [[ "$dlq_url" != "null" ]]; then
                feeder_dlq_urls+=("$dlq_url|$feeder_name")
            fi
        done < <(echo "$feeders_json" | jq -r 'to_entries[] | "\(.key)|\(.value.sqs_dlq_url)"')
    fi

    log_info "Monitoring queues..."
    log_detail "  - Completion: $completion_queue_url"
    log_detail "  - Cirrus Process DLQ: ${cirrus_process_dlq_url:-N/A}"
    if [[ ${#feeder_dlq_urls[@]} -gt 0 ]]; then
        for entry in "${feeder_dlq_urls[@]}"; do
            log_detail "  - Feeder DLQ: ${entry%|*} (${entry#*|})"
        done
    fi

    # Track completions
    local completed_count=0
    local failed_count=0
    declare -a completed_arns
    declare -a failed_arns

    # Poll for messages
    while [[ $elapsed -lt $timeout_seconds ]]; do
        local cycle=$(($elapsed / $cycle_time + 1))

        # Check DLQs for failures first
        log_info "[${cycle}/${max_cycles}] Completed: $completed_count/$expected_count | Failed: $failed_count"

        # Check Cirrus process DLQ
        if [[ -n "$cirrus_process_dlq_url" ]]; then
            local dlq_count dlq_error
            dlq_count=$(aws sqs get-queue-attributes \
                --queue-url "$cirrus_process_dlq_url" \
                --attribute-names ApproximateNumberOfMessages \
                --output json 2>/dev/null | \
                jq -r '.Attributes.ApproximateNumberOfMessages // "0"' 2>&1)
            dlq_error=$?

            if [[ $dlq_error -ne 0 ]]; then
                log_warn "  Failed to query Cirrus Process DLQ (exit code: $dlq_error)"
            elif [[ "$dlq_count" -gt 0 ]]; then
                # Inspect and log the failure, then continue polling
                if inspect_dlq_failure "$cirrus_process_dlq_url" "Cirrus Process DLQ"; then
                    failed_count=$((failed_count + 1))
                    failed_arns+=("DLQ:Cirrus-Process")
                    log_warn "Recorded DLQ failure, continuing to poll for remaining completions..."
                fi
            fi
        fi

        # Check feeder DLQs
        if [[ ${#feeder_dlq_urls[@]} -gt 0 ]]; then
            for entry in "${feeder_dlq_urls[@]}"; do
                local dlq_url="${entry%|*}"
                local dlq_name="${entry#*|}"
                local dlq_count dlq_error
                dlq_count=$(aws sqs get-queue-attributes \
                    --queue-url "$dlq_url" \
                    --attribute-names ApproximateNumberOfMessages \
                    --output json 2>/dev/null | \
                    jq -r '.Attributes.ApproximateNumberOfMessages // "0"' 2>&1)
                dlq_error=$?

                if [[ $dlq_error -ne 0 ]]; then
                    log_warn "  Failed to query Feeder DLQ ($dlq_name) (exit code: $dlq_error)"
                elif [[ "$dlq_count" -gt 0 ]]; then
                    # Inspect and log the failure, then continue polling
                    if inspect_dlq_failure "$dlq_url" "Feeder DLQ ($dlq_name)"; then
                        failed_count=$((failed_count + 1))
                        failed_arns+=("DLQ:Feeder-$dlq_name")
                        log_warn "Recorded DLQ failure, continuing to poll for remaining completions..."
                    fi
                fi
            done
        fi

        # Check if we've received all expected completions after DLQ checks
        local total_received=$((completed_count + failed_count))
        if [[ $total_received -ge $expected_count ]]; then
            log_info "All $expected_count workflow(s) have completed (including DLQ failures)"
            break
        fi

        # Check completion queue (receive up to 10 messages at once)
        # Use long polling (20 seconds) to ensure all SQS servers are queried
        # This is critical - short polling (0 seconds) may miss messages
        local messages
        messages=$(aws sqs receive-message \
            --queue-url "$completion_queue_url" \
            --wait-time-seconds 20 \
            --max-number-of-messages 10 \
            --output json 2>/dev/null)

        # Process all received messages
        if [[ -n "$messages" ]] && [[ "$messages" != "null" ]]; then
            local message_count
            message_count=$(echo "$messages" | jq '.Messages | length' 2>/dev/null || echo "0")

            if [[ "$message_count" -gt 0 ]]; then
                log_info "Processing $message_count message(s) from completion queue..."

                for ((i=0; i<message_count; i++)); do
                    local receipt_handle
                    receipt_handle=$(echo "$messages" | jq -r ".Messages[$i].ReceiptHandle")

                    local message_body
                    message_body=$(echo "$messages" | jq -r ".Messages[$i].Body")

                    # Messages come from EventBridge (Step Functions Execution Status Change)
                    local status execution_arn

                    if echo "$message_body" | jq -e '.detail.status' > /dev/null 2>&1; then
                        status=$(echo "$message_body" | jq -r '.detail.status')
                        execution_arn=$(echo "$message_body" | jq -r '.detail.executionArn // "unknown"')
                        log_info "  Execution status: $status"
                        log_detail "  Execution ARN: $execution_arn"

                        # Validate execution start time (time-based filtering)
                        if [[ "$execution_arn" != "unknown" ]] && [[ -n "$TEST_START_EPOCH" ]]; then
                            local execution_details execution_start_time is_valid_time
                            execution_details=$(aws stepfunctions describe-execution \
                                --execution-arn "$execution_arn" \
                                --output json 2>/dev/null || echo '{}')

                            if [[ "$execution_details" != "{}" ]]; then
                                execution_start_time=$(echo "$execution_details" | jq -r '.startDate // empty')

                                if [[ -n "$execution_start_time" ]]; then
                                    # Convert execution start time to epoch for numerical comparison
                                    # This handles different timezone formats (Z, +00:00, -08:00, etc.)
                                    # Supports both GNU date (Linux) and BSD date (macOS).
                                    local execution_start_epoch
                                    execution_start_epoch=$(
                                        date -d "$execution_start_time" +%s 2>/dev/null \
                                        || date -j -f "%Y-%m-%dT%H:%M:%SZ" "${execution_start_time%%.*}Z" +%s 2>/dev/null \
                                        || echo ""
                                    )

                                    if [[ -n "$execution_start_epoch" ]] && [[ "$execution_start_epoch" =~ ^[0-9]+$ ]]; then
                                        # Compare epochs numerically
                                        if [[ $execution_start_epoch -ge $TEST_START_EPOCH ]]; then
                                            log_detail "  ✓ Execution start time validated: $execution_start_time (after test start)"
                                            is_valid_time=true
                                        else
                                            log_warn "  •  Execution started BEFORE test run!"
                                            log_detail "     Test Start:      $TEST_START_TIME (epoch: $TEST_START_EPOCH)"
                                            log_detail "     Execution Start: $execution_start_time (epoch: $execution_start_epoch)"
                                            log_warn "     This execution may be from a previous test run"
                                            is_valid_time=false
                                        fi
                                    else
                                        log_warn "  Could not parse execution start time for comparison"
                                        is_valid_time=true  # Assume valid if we can't verify
                                    fi
                                else
                                    log_warn "  Could not extract execution start time"
                                    is_valid_time=true  # Assume valid if we can't verify
                                fi
                            else
                                log_warn "  Could not query execution details"
                                is_valid_time=true  # Assume valid if we can't verify
                            fi
                        else
                            is_valid_time=true  # No validation possible
                        fi
                    else
                        log_warn "  Unexpected message format, skipping..."
                        status="UNKNOWN"
                        is_valid_time=false
                    fi

                    # Delete the message
                    aws sqs delete-message \
                        --queue-url "$completion_queue_url" \
                        --receipt-handle "$receipt_handle" \
                        --output json > /dev/null 2>&1

                    # Track result only if time validation passed
                    if [[ "$is_valid_time" == "true" ]]; then
                        case "$status" in
                            SUCCEEDED)
                                completed_count=$((completed_count + 1))
                                completed_arns+=("$execution_arn")
                                log_success "  Workflow completed successfully! ($completed_count/$expected_count)"
                                ;;
                            FAILED|TIMED_OUT|ABORTED)
                                failed_count=$((failed_count + 1))
                                failed_arns+=("$execution_arn")
                                log_error "  Workflow failed with status: $status"
                                ;;
                            UNKNOWN)
                                log_warn "  Skipping message with unknown format"
                                ;;
                        esac
                    else
                        log_warn "  •  Skipping execution due to time validation failure (likely from previous test run)"
                    fi

                    # Check if we've received all expected completions after each message
                    local total_received=$((completed_count + failed_count))
                    if [[ $total_received -ge $expected_count ]]; then
                        log_info "All $expected_count workflow(s) have completed"
                        break 2  # Break out of both loops
                    fi
                done
            fi
        fi

        # Check if we've received all expected completions
        local total_received=$((completed_count + failed_count))
        if [[ $total_received -ge $expected_count ]]; then
            break
        fi

        # Wait for next cycle (the long-poll already waited 20s, add short delay for DLQ checks)
        sleep "$sleep_time"
        elapsed=$((elapsed + cycle_time))
    done

    # Report final results
    log_info ""
    log_info "========================================="
    log_info "Completion Summary"
    log_info "========================================="
    log_success "Succeeded: $completed_count/$expected_count"

    # Use appropriate color for failed count
    if [[ $failed_count -gt 0 ]]; then
        log_error "Failed: $failed_count/$expected_count"
    else
        log_success "Failed: $failed_count/$expected_count"
    fi

    if [[ $completed_count -gt 0 ]] && [[ "$CI_MODE" != "true" ]]; then
        log_info ""
        log_info "Successful executions:"
        for arn in "${completed_arns[@]}"; do
            log_success "  $arn"
        done
    fi

    if [[ $failed_count -gt 0 ]] && [[ "$CI_MODE" != "true" ]]; then
        log_info ""
        log_info "Failed executions:"
        for arn in "${failed_arns[@]}"; do
            log_error "  $arn"
        done
    fi

    local total_received=$((completed_count + failed_count))
    if [[ $total_received -lt $expected_count ]]; then
        log_warn ""
        log_warn "Timeout reached - only received $total_received/$expected_count completion(s)"
        return 1
    fi

    # Return success only if all workflows succeeded
    if [[ $failed_count -gt 0 ]]; then
        return 1
    fi

    return 0
}

validate_test_infra_deployed() {
    local test_name="$1"
    local test_tmp_dir="$TMP_DIR/$test_name"

    if [[ ! -f "$test_tmp_dir/outputs.json" ]]; then
        log_error "Test infrastructure not deployed for: $test_name (no cached outputs found)"
        log_info "Run './run-test.sh --state-bucket <bucket> $test_name --deploy' first."
        exit 1
    fi
}

run_test() {
    local test_name="$1"
    local action="$2"  # plan, deploy, apply, submit, or destroy

    # Validate prerequisites
    validate_test_exists "$test_name"

    # For submit-only, we only need test infra (not mock infra necessarily)
    if [[ "$action" == "submit" ]]; then
        validate_test_infra_deployed "$test_name"

        # Submit payloads - count stored in global variable
        submit_payloads "$test_name"

        if [[ "$SUBMITTED_PAYLOAD_COUNT" -gt 0 ]]; then
            poll_completions "$test_name" "$SUBMITTED_PAYLOAD_COUNT"
        else
            log_info "Skipping polling as no payloads were submitted."
        fi

        return
    fi

    # All other actions require mock infra
    validate_mock_infra_deployed

    # For destroy, purge queues then run destroy
    if [[ "$action" == "destroy" ]]; then
        local test_tmp_dir="$TMP_DIR/$test_name"
        if [[ ! -d "$test_tmp_dir" ]]; then
            log_warn "Test cache directory not found: $test_tmp_dir"
            log_warn "Attempting destroy using S3 state directly..."
        fi

        # Purge queues before destroying infrastructure
        log_info "Purging test queues before destroy..."

        local completion_queue_url cirrus_process_dlq_url
        completion_queue_url=$(read_mock_output '.completion_queue.value.url // empty')
        cirrus_process_dlq_url=$(read_mock_output '.cirrus_process_dlq_url.value // empty')

        # Purge completion queue
        if [[ -n "$completion_queue_url" ]]; then
            log_info "Purging completion queue..."
            aws sqs purge-queue --queue-url "$completion_queue_url" 2>/dev/null || log_warn "Could not purge completion queue"
        fi

        # Purge Cirrus process DLQ
        if [[ -n "$cirrus_process_dlq_url" ]]; then
            log_info "Purging Cirrus process DLQ..."
            aws sqs purge-queue --queue-url "$cirrus_process_dlq_url" 2>/dev/null || log_warn "Could not purge Cirrus process DLQ"
        fi

        # Purge feeder DLQs (only if cached outputs exist)
        if [[ -f "$TMP_DIR/$test_name/outputs.json" ]]; then
            local feeders_json
            feeders_json=$(read_test_output "$test_name" '.feeders.value // {}')

            if [[ "$feeders_json" != "{}" ]] && [[ -n "$feeders_json" ]]; then
                while IFS='|' read -r feeder_name dlq_url; do
                    if [[ -n "$dlq_url" ]] && [[ "$dlq_url" != "null" ]]; then
                        log_info "Purging feeder DLQ: $feeder_name"
                        aws sqs purge-queue --queue-url "$dlq_url" 2>/dev/null || log_warn "Could not purge feeder DLQ"
                    fi
                done < <(echo "$feeders_json" | jq -r 'to_entries[] | "\(.key)|\(.value.sqs_dlq_url)"')
            fi
        fi

        run_terraform "$test_name" "destroy"
        return
    fi

    # Setup test environment (creates tmp directory for cached outputs)
    setup_test_environment "$test_name"

    # Run terraform with appropriate action (plan or apply)
    local tf_action="$action"
    if [[ "$action" == "deploy" ]] || [[ "$action" == "apply" ]]; then
        tf_action="apply"
    fi
    run_terraform "$test_name" "$tf_action"

    # If full apply (not just deploy), submit all payloads and poll for completions
    if [[ "$action" == "apply" ]]; then
        # Submit payloads - count stored in global variable
        submit_payloads "$test_name"

        if [[ "$SUBMITTED_PAYLOAD_COUNT" -gt 0 ]]; then
            poll_completions "$test_name" "$SUBMITTED_PAYLOAD_COUNT"
        else
            log_info "Skipping polling as no payloads were submitted."
        fi

        return
    fi
}

# =============================================================================
# Main
# =============================================================================

main() {
    # Parse arguments
    if [[ $# -eq 0 ]]; then
        log_error "No arguments provided"
        show_help
        exit 1
    fi

    # Check for flags at the beginning (allow all in any order)
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --profile)
                if [[ $# -lt 2 ]]; then
                    log_error "--profile requires a profile name"
                    exit 1
                fi
                export AWS_PROFILE="$2"
                log_info "Using AWS profile: $AWS_PROFILE"
                shift 2
                ;;
            --region)
                if [[ $# -lt 2 ]]; then
                    log_error "--region requires a region name"
                    exit 1
                fi
                export AWS_DEFAULT_REGION="$2"
                log_info "Using AWS region: $AWS_DEFAULT_REGION"
                shift 2
                ;;
            --state-bucket)
                if [[ $# -lt 2 ]]; then
                    log_error "--state-bucket requires a bucket name"
                    exit 1
                fi
                STATE_BUCKET="$2"
                log_info "Using state bucket: $STATE_BUCKET"
                shift 2
                ;;
            --state-key-prefix)
                if [[ $# -lt 2 ]]; then
                    log_error "--state-key-prefix requires a prefix"
                    exit 1
                fi
                STATE_KEY_PREFIX="$2"
                log_info "Using state key prefix: $STATE_KEY_PREFIX"
                shift 2
                ;;
            --state-region)
                if [[ $# -lt 2 ]]; then
                    log_error "--state-region requires a region"
                    exit 1
                fi
                STATE_REGION="$2"
                log_info "Using state region: $STATE_REGION"
                shift 2
                ;;
            --ci)
                CI_MODE=true
                export TF_IN_AUTOMATION=1
                log_info "Running in CI mode (non-interactive)"
                shift
                ;;
            *)
                # Not a flag we recognize, break to handle commands
                break
                ;;
        esac
    done

    # After parsing flags, check if we have any command left
    if [[ $# -eq 0 ]]; then
        log_error "No command provided"
        show_help
        exit 1
    fi

    case "$1" in
        --deploy-deps)
            validate_state_config
            deploy_dependencies
            ;;
        --destroy-deps)
            validate_state_config
            destroy_dependencies
            ;;
        --list)
            list_tests
            exit 0
            ;;
        --help|-h)
            show_help
            exit 0
            ;;
        --plan|--deploy|--submit|--destroy)
            log_error "Test name required before $1 flag"
            show_help
            exit 1
            ;;
        *)
            # Test execution - first arg is test name
            local test_name="$1"
            local action="apply"  # default action (deploy + submit + poll)

            # Check for optional second argument
            if [[ $# -ge 2 ]]; then
                case "$2" in
                    --plan)
                        action="plan"
                        ;;
                    --deploy)
                        action="deploy"
                        ;;
                    --submit)
                        action="submit"
                        ;;
                    --destroy)
                        action="destroy"
                        ;;
                    *)
                        log_error "Unknown option: $2"
                        show_help
                        exit 1
                        ;;
                esac
            fi

            validate_state_config
            run_test "$test_name" "$action"
            ;;
    esac
}

main "$@"
