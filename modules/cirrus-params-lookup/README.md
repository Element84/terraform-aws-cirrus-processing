# Cirrus Params Lookup Module

Retrieves deployment parameters from SSM Parameter Store for an existing Cirrus core deployment.

## Overview

1. **Queries SSM parameters** under `/deployment/{deployment_name}/` prefix
2. **Returns standardized parameters** including buckets, queues, topics, and configuration values
3. **Enables integration** with existing Cirrus deployments without hardcoding resource identifiers

Use this module to gather parameters from an existing cirrus-core deployment for integration with processing components.
This SSM intermediary enables decoupling of processing and core infrastructure.

---

## Reference

<!-- BEGIN_TF_DOCS -->
### Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.13.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.0 |

### Providers

| Name | Version |
|------|---------|
| <a name="provider_aws"></a> [aws](#provider\_aws) | ~> 6.0 |

### Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_deployment_name"></a> [deployment\_name](#input\_deployment\_name) | Name of the Cirrus deployment to query parameters for. | `string` | n/a | yes |

### Outputs

| Name | Description |
|------|-------------|
| <a name="output_cirrus_params"></a> [cirrus\_params](#output\_cirrus\_params) | Cirrus deployment parameters from SSM Parameter Store. Keys match SSM parameter names (uppercase). |
<!-- END_TF_DOCS -->
