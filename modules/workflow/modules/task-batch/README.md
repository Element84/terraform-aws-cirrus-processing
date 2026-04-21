# Task Batch Module

Creates AWS resources for a Batch-based Cirrus task.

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

### Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_is_fargate"></a> [is\_fargate](#input\_is\_fargate) | Whether the compute environment is Fargate-based. | `bool` | n/a | yes |
| <a name="input_is_public"></a> [is\_public](#input\_is\_public) | Whether the compute environment is in a public subnet. | `bool` | n/a | yes |
| <a name="input_job_queue_arn"></a> [job\_queue\_arn](#input\_job\_queue\_arn) | ARN of the Batch job queue. | `string` | n/a | yes |
| <a name="input_payload_bucket"></a> [payload\_bucket](#input\_payload\_bucket) | Cirrus payload bucket name for automatic S3 permissions. | `string` | n/a | yes |
| <a name="input_resource_prefix"></a> [resource\_prefix](#input\_resource\_prefix) | String prefix for all named resources. | `string` | n/a | yes |
| <a name="input_task_config"></a> [task\_config](#input\_task\_config) | Configuration for the Batch task.<br/><br/>`name`: Identifier for the task.<br/><br/>`role_statements`: Optional list of IAM policy statements for the job role.<br/>- `sid`: Statement ID (required)<br/>- `effect`: Allow or Deny (required)<br/>- `actions`: List of allowed actions (optional, mutually exclusive with `not_actions`)<br/>- `resources`: List of resource ARNs (optional, mutually exclusive with `not_resources`)<br/>- `not_actions`: List of excluded actions (optional)<br/>- `not_resources`: List of excluded resource ARNs (optional)<br/>- `conditions`: Optional list of IAM conditions<br/>  - `test`: Condition operator, e.g. StringEquals (required)<br/>  - `variable`: Condition key (required)<br/>  - `values`: List of condition values (required)<br/><br/>`batch`: Batch job definition configuration (required).<br/>- `container_properties`: JSON string for container configuration (required)<br/>- `resolve_ecr_tag_to_digest`: Resolve mutable ECR tags to immutable digests (default: false)<br/>- `timeout_seconds`: Job timeout in seconds (optional)<br/>- `scheduling_priority`: Priority for fair share scheduling (optional)<br/>- `share_identifier`: Share identifier for fair share scheduling (optional)<br/>- `parameters`: Map of default parameter values (optional)<br/>- `retry_strategy`: Optional retry configuration<br/>  - `attempts`: Number of retry attempts (required)<br/>  - `evaluate_on_exit`: Optional list of exit-condition evaluations<br/>    - `action`: Action to take, e.g. RETRY or EXIT (required)<br/>    - `on_exit_code`: Exit code pattern to match (optional)<br/>    - `on_reason`: Reason pattern to match (optional)<br/>    - `on_status_reason`: Status reason pattern to match (optional) | <pre>object({<br/>    name = string<br/><br/>    role_statements = optional(list(object({<br/>      sid           = string<br/>      effect        = string<br/>      actions       = optional(list(string))<br/>      resources     = optional(list(string))<br/>      not_actions   = optional(list(string))<br/>      not_resources = optional(list(string))<br/>      conditions = optional(list(object({<br/>        test     = string<br/>        variable = string<br/>        values   = list(string)<br/>      })))<br/>    })))<br/><br/>    batch = object({<br/>      container_properties      = string<br/>      resolve_ecr_tag_to_digest = optional(bool, false)<br/>      timeout_seconds           = optional(number)<br/>      scheduling_priority       = optional(number)<br/>      share_identifier          = optional(string)<br/>      parameters                = optional(map(string))<br/>      retry_strategy = optional(object({<br/>        attempts = number<br/>        evaluate_on_exit = optional(list(object({<br/>          action           = string<br/>          on_exit_code     = optional(string)<br/>          on_reason        = optional(string)<br/>          on_status_reason = optional(string)<br/>        })))<br/>      }))<br/>    })<br/>  })</pre> | n/a | yes |
| <a name="input_workflow_name"></a> [workflow\_name](#input\_workflow\_name) | Name of the parent workflow. | `string` | n/a | yes |
| <a name="input_common_tags"></a> [common\_tags](#input\_common\_tags) | Common tags to apply to taggable resources (Batch job definition, IAM roles). | `map(string)` | `{}` | no |
| <a name="input_execution_role_arn"></a> [execution\_role\_arn](#input\_execution\_role\_arn) | Optional ARN of the ECS task execution role.<br/>- For Fargate: If not provided, one will be auto-created with standard permissions.<br/>- For EC2: If not provided, the instance profile role will be used.<br/>- If provided: Will be used for infrastructure operations (ECR pull, CloudWatch logs, etc.) | `string` | `null` | no |

### Outputs

| Name | Description |
|------|-------------|
| <a name="output_job_definition_arn"></a> [job\_definition\_arn](#output\_job\_definition\_arn) | ARN of the Batch job definition. |
| <a name="output_job_definition_arn_prefix"></a> [job\_definition\_arn\_prefix](#output\_job\_definition\_arn\_prefix) | ARN prefix of the Batch job definition (without revision number). |
| <a name="output_job_queue_arn"></a> [job\_queue\_arn](#output\_job\_queue\_arn) | ARN of the Batch job queue. |
| <a name="output_role_arn"></a> [role\_arn](#output\_role\_arn) | ARN of the Batch job role. |
| <a name="output_share_identifier"></a> [share\_identifier](#output\_share\_identifier) | Share identifier for fair share scheduling (if provided). |
<!-- END_TF_DOCS -->
