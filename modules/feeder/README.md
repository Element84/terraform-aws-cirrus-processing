# Feeder Module

Creates event-driven infrastructure for triggering Cirrus workflows.

## Overview

1. **Receives external events** via S3 bucket notifications and/or SNS topic subscriptions
2. **Queues events** in an SQS queue (with DLQ for failed messages)
3. **Processes events** through a Lambda function (converting event payload to Cirrus Process Payload via code you provide)
4. **Forwards payloads** to the Cirrus Process Queue for triggering workflow execution

## Architecture

```mermaid
graph TB
    external_s3["S3 Bucket*"]
    external_sns["SNS Topic*"]

    subgraph module["Feeder Module"]
        sqs["SQS Queue<br/>"]
        dlq["DLQ"]
        lambda["Feeder Lambda"]
    end

    process_queue["Process Queue<br/>(Cirrus Core)"]

    external_s3 -.->|S3 notifications| sqs
    external_sns -.->|SNS subscription| sqs
    sqs --> lambda
    sqs -->|Failed messages| dlq
    lambda -->|Cirrus Process Payload| process_queue

    classDef optional stroke-dasharray: 5 5
    class external_s3,external_sns optional

    style module fill:#f9f9f9,stroke:#333,stroke-width:2px
```

> **Note:** Terraform's `aws_s3_bucket_notification` replaces all notifications on the target bucket. Use SNS as intermediary if multiple feeders are triggered by the same bucket.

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

### Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_feeder_config"></a> [feeder\_config](#input\_feeder\_config) | Feeder configuration.<br/><br/>`name`: Unique identifier for this feeder. Valid characters: [A-Za-z0-9-]<br/>`role_statements`: Additional IAM policy statements for the Lambda role<br/><br/>`lambda`: Lambda function configuration (required)<br/>  - `vpc_enabled`: Deploy in VPC<br/>  - `ecr_image_uri`: ECR image URI for container-based Lambda<br/>  - `resolve_ecr_tag_to_digest`: Force updates when mutable tag changes<br/>  - `filename`: Local ZIP file path (relative to root module)<br/>  - `s3_bucket` + `s3_key`: S3-hosted ZIP file<br/>  - `handler`: Function handler (for ZIP packages)<br/>  - `runtime`: Lambda runtime (for ZIP packages)<br/>  - `timeout_seconds`: Function timeout (default: 30)<br/>  - `memory_mb`: Memory allocation in MB (default: 128)<br/>  - `ephemeral_storage_mb`: /tmp storage in MB (default: 512)<br/>  - `architectures`: CPU architectures (default: ["x86\_64"])<br/>  - `env_vars`: Environment variables<br/>  - `image_config`: Container image overrides<br/>  - `description`: Function description<br/>  - `publish`: Publish versions<br/>  - `provisioned_concurrent_executions`: Number of instances to keep warm (WARNING: significant cost implications)<br/>  - `reserved_concurrent_executions`: Maximum concurrent executions (-1 for unreserved)<br/>  - `alias_name`: Alias name for provisioned concurrency (default: "provisioned")<br/><br/>`sqs`: Optional SQS queue configuration<br/>  - `delay_seconds`, `max_message_size`, `message_retention_seconds`<br/>  - `receive_wait_time_seconds`, `visibility_timeout_seconds`<br/>  - `max_receive_count`: Messages before DLQ (default: 5)<br/><br/>`triggers`: Event sources for the feeder<br/>  - `s3`: List of S3 bucket notification configurations<br/>  - `sns`: List of SNS topic subscription configurations | <pre>object({<br/>    name = string<br/><br/>    role_statements = optional(list(object({<br/>      sid           = string<br/>      effect        = string<br/>      actions       = optional(list(string))<br/>      resources     = optional(list(string))<br/>      not_actions   = optional(list(string))<br/>      not_resources = optional(list(string))<br/>      conditions = optional(list(object({<br/>        test     = string<br/>        variable = string<br/>        values   = list(string)<br/>      })))<br/>    })), [])<br/><br/>    lambda = object({<br/>      # Network - required<br/>      vpc_enabled = bool<br/><br/>      # Code source (one of these required)<br/>      ecr_image_uri             = optional(string)<br/>      resolve_ecr_tag_to_digest = optional(bool, false)<br/>      filename                  = optional(string)<br/>      s3_bucket                 = optional(string)<br/>      s3_key                    = optional(string)<br/><br/>      # Runtime configuration<br/>      handler              = optional(string)<br/>      runtime              = optional(string)<br/>      timeout_seconds      = optional(number, 30)<br/>      memory_mb            = optional(number, 128)<br/>      ephemeral_storage_mb = optional(number, 512)<br/>      architectures        = optional(list(string), ["x86_64"])<br/>      publish              = optional(bool, false)<br/><br/>      # Concurrency configuration<br/>      provisioned_concurrent_executions = optional(number)<br/>      reserved_concurrent_executions    = optional(number, -1)<br/>      alias_name                        = optional(string, "provisioned")<br/><br/>      # Environment<br/>      env_vars = optional(map(string), {})<br/><br/>      # Container image config<br/>      image_config = optional(object({<br/>        command           = optional(list(string))<br/>        entry_point       = optional(list(string))<br/>        working_directory = optional(string)<br/>      }))<br/><br/>      # Metadata<br/>      description = optional(string)<br/>    })<br/><br/>    sqs = optional(object({<br/>      delay_seconds              = optional(number)<br/>      max_message_size           = optional(number)<br/>      message_retention_seconds  = optional(number)<br/>      receive_wait_time_seconds  = optional(number)<br/>      visibility_timeout_seconds = optional(number)<br/>      max_receive_count          = optional(number, 5)<br/>    }))<br/><br/>    triggers = optional(object({<br/>      s3 = optional(list(object({<br/>        bucket_name   = string<br/>        bucket_arn    = string<br/>        events        = list(string)<br/>        filter_prefix = optional(string)<br/>        filter_suffix = optional(string)<br/>      })), [])<br/><br/>      sns = optional(list(object({<br/>        topic_arn            = string<br/>        delivery_policy      = optional(string)<br/>        filter_policy        = optional(string)<br/>        filter_policy_scope  = optional(string)<br/>        raw_message_delivery = optional(bool)<br/>      })), [])<br/>    }))<br/>  })</pre> | n/a | yes |
| <a name="input_process_queue"></a> [process\_queue](#input\_process\_queue) | Process queue URL and ARN for feeder output. | <pre>object({<br/>    url = string<br/>    arn = string<br/>  })</pre> | n/a | yes |
| <a name="input_resource_prefix"></a> [resource\_prefix](#input\_resource\_prefix) | String prefix for all named resources. | `string` | n/a | yes |
| <a name="input_common_tags"></a> [common\_tags](#input\_common\_tags) | Common tags to apply to taggable resources (Lambda function, SQS queues, IAM role). | `map(string)` | `{}` | no |
| <a name="input_vpc_security_group_ids"></a> [vpc\_security\_group\_ids](#input\_vpc\_security\_group\_ids) | Security Group IDs for VPC-enabled Lambdas. Required if `feeder_config.lambda.vpc_enabled` is true. | `list(string)` | `[]` | no |
| <a name="input_vpc_subnet_ids"></a> [vpc\_subnet\_ids](#input\_vpc\_subnet\_ids) | Subnet IDs for VPC-enabled Lambdas. Required if `feeder_config.lambda.vpc_enabled` is true. | `list(string)` | `[]` | no |
| <a name="input_vpc_subnet_ids_are_public"></a> [vpc\_subnet\_ids\_are\_public](#input\_vpc\_subnet\_ids\_are\_public) | Whether the provided subnets are public.<br/>Must be false if `feeder_config.lambda.vpc_enabled` is true." | `bool` | `null` | no |

### Outputs

| Name | Description |
|------|-------------|
| <a name="output_feeder"></a> [feeder](#output\_feeder) | Feeder resource outputs. |
<!-- END_TF_DOCS -->
