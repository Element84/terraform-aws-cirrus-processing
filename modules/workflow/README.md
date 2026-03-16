# Workflow Module

Creates AWS Step Functions state machines with Lambda and/or Batch task execution for Cirrus data processing workflows.

## Overview

1. **Provisions Lambda tasks** as AWS Lambda functions with VPC configuration and IAM roles
2. **Creates Batch task job definitions** linked to existing compute environment job queues
3. **Templates state machine definition** with task ARNs, Cirrus core parameters, and any used-defined variables
4. **Establishes IAM permissions** for state machine to invoke tasks and manage Batch jobs

State machine definitions reference tasks by name and are templated with three variable namespaces: `builtin` (Cirrus parameters), `tasks` (task ARNs), and user-defined variables from `state_machine_vars`.

Batch tasks require compute resources from the compute module (or equivalent outputs from an externally-managed module). Pass compute module outputs via `workflow_compute` and reference them by key in task configuration.

## Architecture

```mermaid
graph TB
    cirrus["Cirrus Core Parameters<br/>(from SSM)"]
    compute["Compute Module<br/>(Job Queue ARNs)"]

    subgraph module["Workflow Module"]
        subgraph tasks["Task Provisioning"]
            lambda["Lambda Tasks*<br/>- Function + IAM role"]
            batch["Batch Tasks*<br/>- Job definition + IAM role"]
        end

        template["State Machine Templating<br/>- Task ARNs<br/>- Cirrus params<br/>- User-defined variables"]

        role["State Machine IAM Role<br/>- Task invocation<br/>- Batch management*"]

        sm["Step Functions<br/>State Machine / Workflow"]
    end

    cirrus -->|builtin namespace| template
    compute -.->|Queue ARNs| batch
    lambda -->|Task ARNs| template
    batch -->|Task ARNs| template
    template -->|Rendered state machine JSON| sm
    role --> sm

    classDef optional stroke-dasharray: 5 5
    class lambda,batch optional

    style module fill:#f5f5f5,stroke:#999,stroke-width:1px
```

*\* Tasks and Batch management permissions are conditionally created based on workflow configuration*

---

## Reference

<!-- BEGIN_TF_DOCS -->
### Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.13.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 6.0 |

### Providers

| Name | Version |
|------|---------|
| <a name="provider_aws"></a> [aws](#provider\_aws) | >= 6.0 |

### Modules

| Name | Source | Version |
|------|--------|---------|
| <a name="module_task_batch"></a> [task\_batch](#module\_task\_batch) | ./modules/task-batch | n/a |
| <a name="module_task_lambda"></a> [task\_lambda](#module\_task\_lambda) | ./modules/task-lambda | n/a |

### Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_cirrus_params"></a> [cirrus\_params](#input\_cirrus\_params) | Map of Cirrus deployment parameters from SSM.<br/>These parameters are merged under the 'builtin' namespace for state machine templating.<br/><br/>Common keys include:<br/>  - CIRRUS\_PREFIX<br/>  - CIRRUS\_PAYLOAD\_BUCKET<br/>  - CIRRUS\_DATA\_BUCKET<br/>  - CIRRUS\_PROCESS\_QUEUE\_URL<br/>  - CIRRUS\_PROCESS\_QUEUE\_ARN<br/>  - CIRRUS\_WORKFLOW\_EVENT\_TOPIC\_ARN<br/>  - CIRRUS\_PUBLISH\_TOPIC\_ARN<br/>  - CIRRUS\_LOG\_LEVEL<br/>  - CIRRUS\_STATE\_DB<br/>  - CIRRUS\_PRE\_BATCH\_LAMBDA\_ARN<br/>  - CIRRUS\_POST\_BATCH\_LAMBDA\_ARN<br/>  ... | `map(string)` | n/a | yes |
| <a name="input_resource_prefix"></a> [resource\_prefix](#input\_resource\_prefix) | String prefix for all named resources. | `string` | n/a | yes |
| <a name="input_workflow_config"></a> [workflow\_config](#input\_workflow\_config) | Complete workflow definition including tasks and state machine.<br/><br/>`name`: Identifier for the workflow. Must be unique per regional cirrus deployment.<br/><br/>`publish`: Whether to publish a version of the state machine (default: false).<br/><br/>`state_machine_filepath`: Path to the ASL (Amazon States Language) JSON file for the state machine.<br/><br/>`role_statements`: Optional list of additional IAM policy statements for the state machine execution role.<br/>- `sid`: Statement ID (required)<br/>- `effect`: Allow or Deny (required)<br/>- `actions`: List of allowed actions (optional, mutually exclusive with `not_actions`)<br/>- `resources`: List of resource ARNs (optional, mutually exclusive with `not_resources`)<br/>- `not_actions`: List of excluded actions (optional)<br/>- `not_resources`: List of excluded resource ARNs (optional)<br/>- `conditions`: Optional list of IAM conditions<br/>  - `test`: Condition operator, e.g. StringEquals (required)<br/>  - `variable`: Condition key (required)<br/>  - `values`: List of condition values (required)<br/><br/>`tasks`: Optional list of task definitions (default: []).<br/>- `name`: Identifier for the task (required)<br/>- `type`: Task type, one of "lambda" or "batch" (required)<br/>- `role_statements`: Optional list of additional IAM policy statements for the task role<br/>  - (same structure as workflow-level `role_statements` above)<br/>- `lambda`: Lambda function configuration (required when type is "lambda")<br/>  - `vpc_enabled`: Deploy in VPC (required)<br/>  - `description`: Function description (optional)<br/>  - `ecr_image_uri`: ECR image URI for container-based Lambda (optional)<br/>  - `resolve_ecr_tag_to_digest`: Force updates when mutable tag changes (optional)<br/>  - `filename`: Local ZIP file path, relative to root module (optional)<br/>  - `s3_bucket`: S3 bucket containing the deployment package (optional)<br/>  - `s3_key`: S3 key of the deployment package (optional)<br/>  - `handler`: Function handler, for ZIP packages (optional)<br/>  - `runtime`: Lambda runtime, for ZIP packages (optional)<br/>  - `timeout_seconds`: Function timeout in seconds (optional)<br/>  - `memory_mb`: Memory allocation in MB (optional)<br/>  - `ephemeral_storage_mb`: /tmp storage in MB (optional)<br/>  - `architectures`: CPU architectures, e.g. ["x86\_64"] or ["arm64"] (optional)<br/>  - `env_vars`: Map of environment variables (optional)<br/>  - `publish`: Publish versions (optional)<br/>  - `image_config`: Optional container image overrides<br/>    - `command`: Override CMD for the container (optional)<br/>    - `entry_point`: Override ENTRYPOINT for the container (optional)<br/>    - `working_directory`: Override working directory (optional)<br/>- `batch`: Batch job definition configuration (required when type is "batch")<br/>  - `compute_name`: Key into the `workflow_compute` map (required)<br/>  - `execution_role_arn`: Override execution role ARN (optional; Fargate: auto-created if null, EC2: uses instance profile if null)<br/>  - `container_properties`: JSON string for container configuration (required)<br/>  - `resolve_ecr_tag_to_digest`: Force updates when mutable tag changes (optional)<br/>  - `timeout_seconds`: Job timeout in seconds (optional)<br/>  - `scheduling_priority`: Priority for fair share scheduling (optional)<br/>  - `share_identifier`: Share identifier for fair share scheduling (optional)<br/>  - `parameters`: Map of default parameter values (optional, values must not be empty strings)<br/>  - `retry_strategy`: Optional retry configuration<br/>    - `attempts`: Number of retry attempts (required)<br/>    - `evaluate_on_exit`: Optional list of exit-condition evaluations<br/>      - `action`: Action to take, e.g. RETRY or EXIT (required)<br/>      - `on_exit_code`: Exit code pattern to match (optional)<br/>      - `on_reason`: Reason pattern to match (optional)<br/>      - `on_status_reason`: Status reason pattern to match (optional) | <pre>object({<br/>    name = string<br/><br/>    publish = optional(bool, false)<br/><br/>    state_machine_filepath = string<br/><br/>    role_statements = optional(list(object({<br/>      sid           = string<br/>      effect        = string<br/>      actions       = optional(list(string))<br/>      resources     = optional(list(string))<br/>      not_actions   = optional(list(string))<br/>      not_resources = optional(list(string))<br/>      conditions = optional(list(object({<br/>        test     = string<br/>        variable = string<br/>        values   = list(string)<br/>      })))<br/>    })))<br/><br/>    tasks = optional(list(object({<br/>      name = string<br/>      type = string # "lambda" | "batch"<br/><br/>      role_statements = optional(list(object({<br/>        sid           = string<br/>        effect        = string<br/>        actions       = optional(list(string))<br/>        resources     = optional(list(string))<br/>        not_actions   = optional(list(string))<br/>        not_resources = optional(list(string))<br/>        conditions = optional(list(object({<br/>          test     = string<br/>          variable = string<br/>          values   = list(string)<br/>        })))<br/>      })))<br/><br/>      lambda = optional(object({<br/>        vpc_enabled               = bool<br/>        description               = optional(string)<br/>        ecr_image_uri             = optional(string)<br/>        resolve_ecr_tag_to_digest = optional(bool)<br/>        filename                  = optional(string)<br/>        s3_bucket                 = optional(string)<br/>        s3_key                    = optional(string)<br/>        handler                   = optional(string)<br/>        runtime                   = optional(string)<br/>        timeout_seconds           = optional(number)<br/>        memory_mb                 = optional(number)<br/>        ephemeral_storage_mb      = optional(number)<br/>        architectures             = optional(list(string))<br/>        env_vars                  = optional(map(string))<br/>        publish                   = optional(bool)<br/>        image_config = optional(object({<br/>          command           = optional(list(string))<br/>          entry_point       = optional(list(string))<br/>          working_directory = optional(string)<br/>        }))<br/>      }))<br/><br/>      batch = optional(object({<br/>        compute_name              = string           # Key into var.workflow_compute<br/>        execution_role_arn        = optional(string) # Override execution role (Fargate: auto-created if null, EC2: uses instance profile if null)<br/>        container_properties      = string           # JSON<br/>        resolve_ecr_tag_to_digest = optional(bool)<br/>        timeout_seconds           = optional(number)<br/>        scheduling_priority       = optional(number)<br/>        share_identifier          = optional(string)<br/>        parameters                = optional(map(string))<br/>        retry_strategy = optional(object({<br/>          attempts = number<br/>          evaluate_on_exit = optional(list(object({<br/>            action           = string<br/>            on_exit_code     = optional(string)<br/>            on_reason        = optional(string)<br/>            on_status_reason = optional(string)<br/>          })))<br/>        }))<br/>      }))<br/>    })), [])<br/>  })</pre> | n/a | yes |
| <a name="input_common_tags"></a> [common\_tags](#input\_common\_tags) | Common tags to apply to taggable resources (state machine, IAM roles). | `map(string)` | `{}` | no |
| <a name="input_state_machine_vars"></a> [state\_machine\_vars](#input\_state\_machine\_vars) | Variables to be used in state machine templating.<br/><br/>Structure is flexible - organize however works for your use case.<br/><br/>Example: {<br/>  shared = { api-url = "..." }         # Convention for cross-workflow vars<br/>  my-workflow = {<br/>    queue-url = "..."                  # Per-workflow vars<br/>    preprocess = { timeout = 300 }     # Optional nested task vars<br/>  }<br/>}<br/><br/>The 'builtin' namespace is automatically populated from cirrus\_params.<br/>Reserved top-level keys: builtin, tasks | `any` | `{}` | no |
| <a name="input_vpc_security_group_ids"></a> [vpc\_security\_group\_ids](#input\_vpc\_security\_group\_ids) | Security group IDs for VPC-enabled Lambdas. Not applicable to Batch jobs; those use their compute environment's networking. | `list(string)` | `null` | no |
| <a name="input_vpc_subnet_ids"></a> [vpc\_subnet\_ids](#input\_vpc\_subnet\_ids) | Subnet IDs for VPC-enabled Lambdas. Not applicable to Batch jobs; those use their compute environment's networking. | `list(string)` | `null` | no |
| <a name="input_vpc_subnet_ids_are_public"></a> [vpc\_subnet\_ids\_are\_public](#input\_vpc\_subnet\_ids\_are\_public) | Whether the provided subnets are public. Not applicable to Batch jobs; those use their compute environment's networking. | `bool` | `null` | no |
| <a name="input_workflow_compute"></a> [workflow\_compute](#input\_workflow\_compute) | Map of compute module outputs, keyed by a user-defined name.<br/>Batch tasks reference these by key via `batch.compute_name`. | <pre>map(object({<br/>    job_queue_arn = string<br/>    is_fargate    = bool<br/>    is_public     = bool<br/>  }))</pre> | `{}` | no |

### Outputs

| Name | Description |
|------|-------------|
| <a name="output_state_machine"></a> [state\_machine](#output\_state\_machine) | State machine details. |
| <a name="output_tasks"></a> [tasks](#output\_tasks) | Task outputs, keyed by task name. |
<!-- END_TF_DOCS -->
