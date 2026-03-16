# Task Lambda Module

Creates AWS resources for a Lambda-based Cirrus task.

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
| <a name="input_resource_prefix"></a> [resource\_prefix](#input\_resource\_prefix) | String prefix for all named resources. | `string` | n/a | yes |
| <a name="input_task_config"></a> [task\_config](#input\_task\_config) | Configuration for the Lambda task.<br/><br/>`name`: Identifier for the task. Valid characters: [A-Za-z0-9-]<br/><br/>`role_statements`: Optional list of additional IAM policy statements for the Lambda role.<br/>- `sid`: Statement ID (required)<br/>- `effect`: Allow or Deny (required)<br/>- `actions`: List of allowed actions (optional, mutually exclusive with `not_actions`)<br/>- `resources`: List of resource ARNs (optional, mutually exclusive with `not_resources`)<br/>- `not_actions`: List of excluded actions (optional)<br/>- `not_resources`: List of excluded resource ARNs (optional)<br/>- `conditions`: Optional list of IAM conditions<br/>  - `test`: Condition operator, e.g. StringEquals (required)<br/>  - `variable`: Condition key (required)<br/>  - `values`: List of condition values (required)<br/><br/>`lambda`: Lambda function configuration (required).<br/>- `vpc_enabled`: Deploy in VPC (default: false)<br/>- `description`: Function description (optional)<br/>- `ecr_image_uri`: ECR image URI for container-based Lambda (optional)<br/>- `resolve_ecr_tag_to_digest`: Force updates when mutable tag changes (default: false)<br/>- `filename`: Local ZIP file path, relative to root module (optional)<br/>- `s3_bucket`: S3 bucket containing the deployment package (optional)<br/>- `s3_key`: S3 key of the deployment package (optional)<br/>- `handler`: Function handler, for ZIP packages (optional)<br/>- `runtime`: Lambda runtime, for ZIP packages (optional)<br/>- `timeout_seconds`: Function timeout in seconds (default: 900)<br/>- `memory_mb`: Memory allocation in MB (default: 128)<br/>- `ephemeral_storage_mb`: /tmp storage in MB (default: 512)<br/>- `architectures`: CPU architectures, e.g. ["x86\_64"] or ["arm64"] (default: ["x86\_64"])<br/>- `env_vars`: Map of environment variables (default: {})<br/>- `publish`: Publish versions (default: false)<br/>- `provisioned_concurrent_executions`: Number of instances to keep warm (optional, WARNING: significant cost implications)<br/>- `reserved_concurrent_executions`: Maximum concurrent executions, -1 for unreserved (default: -1)<br/>- `alias_name`: Alias name for provisioned concurrency (default: "provisioned")<br/>- `image_config`: Optional container image overrides<br/>  - `command`: Override CMD for the container (optional)<br/>  - `entry_point`: Override ENTRYPOINT for the container (optional)<br/>  - `working_directory`: Override working directory (optional) | <pre>object({<br/>    name = string<br/><br/>    role_statements = optional(list(object({<br/>      sid           = string<br/>      effect        = string<br/>      actions       = optional(list(string))<br/>      resources     = optional(list(string))<br/>      not_actions   = optional(list(string))<br/>      not_resources = optional(list(string))<br/>      conditions = optional(list(object({<br/>        test     = string<br/>        variable = string<br/>        values   = list(string)<br/>      })))<br/>    })), [])<br/><br/>    lambda = object({<br/>      vpc_enabled               = optional(bool, false)<br/>      description               = optional(string)<br/>      ecr_image_uri             = optional(string)<br/>      resolve_ecr_tag_to_digest = optional(bool, false)<br/>      filename                  = optional(string)<br/>      s3_bucket                 = optional(string)<br/>      s3_key                    = optional(string)<br/>      handler                   = optional(string)<br/>      runtime                   = optional(string)<br/>      timeout_seconds           = optional(number, 900)<br/>      memory_mb                 = optional(number, 128)<br/>      ephemeral_storage_mb      = optional(number, 512)<br/>      architectures             = optional(list(string), ["x86_64"])<br/>      env_vars                  = optional(map(string), {})<br/>      publish                   = optional(bool, false)<br/><br/>      # Concurrency configuration<br/>      provisioned_concurrent_executions = optional(number)<br/>      reserved_concurrent_executions    = optional(number, -1)<br/>      alias_name                        = optional(string, "provisioned")<br/><br/>      image_config = optional(object({<br/>        command           = optional(list(string))<br/>        entry_point       = optional(list(string))<br/>        working_directory = optional(string)<br/>      }))<br/>    })<br/>  })</pre> | n/a | yes |
| <a name="input_workflow_name"></a> [workflow\_name](#input\_workflow\_name) | Name of the parent workflow. | `string` | n/a | yes |
| <a name="input_common_tags"></a> [common\_tags](#input\_common\_tags) | Common tags to apply to taggable resources (Lambda function, IAM role). | `map(string)` | `{}` | no |
| <a name="input_vpc_security_group_ids"></a> [vpc\_security\_group\_ids](#input\_vpc\_security\_group\_ids) | Security Group IDs for VPC-enabled Lambdas. Required if `task_config.lambda.vpc_enabled` is true. | `list(string)` | `[]` | no |
| <a name="input_vpc_subnet_ids"></a> [vpc\_subnet\_ids](#input\_vpc\_subnet\_ids) | Subnet IDs for VPC-enabled Lambdas. Required if `task_config.lambda.vpc_enabled` is true. | `list(string)` | `[]` | no |
| <a name="input_vpc_subnet_ids_are_public"></a> [vpc\_subnet\_ids\_are\_public](#input\_vpc\_subnet\_ids\_are\_public) | Whether the provided subnets are public.<br/>Must be false if `task_config.lambda.vpc_enabled` is true. | `bool` | `null` | no |

### Outputs

| Name | Description |
|------|-------------|
| <a name="output_alias_arn"></a> [alias\_arn](#output\_alias\_arn) | ARN of the Lambda alias (if provisioned concurrency is enabled). |
| <a name="output_alias_name"></a> [alias\_name](#output\_alias\_name) | Name of the Lambda alias (if provisioned concurrency is enabled). |
| <a name="output_function_arn"></a> [function\_arn](#output\_function\_arn) | ARN of the Lambda function. |
| <a name="output_function_name"></a> [function\_name](#output\_function\_name) | Name of the Lambda function. |
| <a name="output_provisioned_concurrency_count"></a> [provisioned\_concurrency\_count](#output\_provisioned\_concurrency\_count) | Number of provisioned concurrent executions. |
| <a name="output_role_arn"></a> [role\_arn](#output\_role\_arn) | ARN of the Lambda execution role. |
<!-- END_TF_DOCS -->
