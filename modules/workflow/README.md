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
            batch["Batch Tasks*<br/>- Job definition"]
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

    style module fill:#f9f9f9,stroke:#333,stroke-width:2px
    style tasks fill:#ffffff,stroke:#666,stroke-width:1px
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
| <a name="input_workflow_config"></a> [workflow\_config](#input\_workflow\_config) | Complete workflow definition including tasks and state machine. | <pre>object({<br/>    name = string<br/><br/>    publish = optional(bool, false)<br/><br/>    state_machine_filepath = string<br/><br/>    role_statements = optional(list(object({<br/>      sid           = string<br/>      effect        = string<br/>      actions       = optional(list(string))<br/>      resources     = optional(list(string))<br/>      not_actions   = optional(list(string))<br/>      not_resources = optional(list(string))<br/>      conditions = optional(list(object({<br/>        test     = string<br/>        variable = string<br/>        values   = list(string)<br/>      })))<br/>    })))<br/><br/>    tasks = optional(list(object({<br/>      name = string<br/>      type = string # "lambda" | "batch"<br/><br/>      role_statements = optional(list(object({<br/>        sid           = string<br/>        effect        = string<br/>        actions       = optional(list(string))<br/>        resources     = optional(list(string))<br/>        not_actions   = optional(list(string))<br/>        not_resources = optional(list(string))<br/>        conditions = optional(list(object({<br/>          test     = string<br/>          variable = string<br/>          values   = list(string)<br/>        })))<br/>      })))<br/><br/>      lambda = optional(object({<br/>        vpc_enabled               = bool<br/>        description               = optional(string)<br/>        ecr_image_uri             = optional(string)<br/>        resolve_ecr_tag_to_digest = optional(bool)<br/>        filename                  = optional(string)<br/>        s3_bucket                 = optional(string)<br/>        s3_key                    = optional(string)<br/>        handler                   = optional(string)<br/>        runtime                   = optional(string)<br/>        timeout_seconds           = optional(number)<br/>        memory_mb                 = optional(number)<br/>        ephemeral_storage_mb      = optional(number)<br/>        architectures             = optional(list(string))<br/>        env_vars                  = optional(map(string))<br/>        publish                   = optional(bool)<br/>        image_config = optional(object({<br/>          command           = optional(list(string))<br/>          entry_point       = optional(list(string))<br/>          working_directory = optional(string)<br/>        }))<br/>      }))<br/><br/>      batch = optional(object({<br/>        compute_name              = string           # Key into var.workflow_compute<br/>        execution_role_arn        = optional(string) # Override execution role (Fargate: auto-created if null, EC2: uses instance profile if null)<br/>        container_properties      = string           # JSON<br/>        resolve_ecr_tag_to_digest = optional(bool)<br/>        timeout_seconds           = optional(number)<br/>        scheduling_priority       = optional(number)<br/>        share_identifier          = optional(string)<br/>        parameters                = optional(map(string))<br/>        retry_strategy = optional(object({<br/>          attempts = number<br/>          evaluate_on_exit = optional(list(object({<br/>            action           = string<br/>            on_exit_code     = optional(string)<br/>            on_reason        = optional(string)<br/>            on_status_reason = optional(string)<br/>          })))<br/>        }))<br/>      }))<br/>    })), [])<br/>  })</pre> | n/a | yes |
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
