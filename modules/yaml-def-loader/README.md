# YAML Definition Loader Module

Loads and templates YAML definition files from a directory for use in Cirrus processing deployments.

## Overview

1. **Discovers definition files** by recursively searching for `definition.yaml` files
2. **Extracts canonical names** from each file's `name` field for use as Terraform keys
3. **Templates YAML content** with namespaced variables (builtin and per-definition)
4. **Validates structure** ensuring names are extractable, non-templated, and non-reserved
5. **Returns HCL objects** for consumption by other Terraform resources

This enables single-source-of-truth configuration for processing components by templating Cirrus core SSM parameters and
shared values into YAML definitions prior to HCL conversion. This eliminates environment-specific HCL duplication and
hardcoded references to core resources.

This module does not verify YAML structure against a downstream module's input variables. It only performs templating
and conversion.

The only requirements enforced here are:
- The `name` field must be a literal string to establish identity before templating.
- The YAML content must compatible with [Terraform's `yamldecode` function](https://developer.hashicorp.com/terraform/language/functions/yamldecode).

**Note:** Using this module is optional. Definitions can be written directly in HCL instead, bypassing this module entirely.

---

## Example

**Input YAML** (`workflows/batch-processor/definition.yaml`):

```yaml
name: batch-processor
state_machine_filepath: workflows/batch-processor/state-machine.json

tasks:
  - name: process-task
    type: batch
    batch:
      compute_name: ${builtin.CIRRUS_PREFIX}-compute
      container_properties: |
        {
          "image": "${shared.ecr_registry}/${shared.processor_repo}:${batch-processor.image_tag}",
          "resourceRequirements": [
            {"type": "VCPU", "value": "2"},
            {"type": "MEMORY", "value": "${batch-processor.task_memory}"}
          ],
          "environment": [
            {"name": "CIRRUS_QUEUE", "value": "${builtin.CIRRUS_PROCESS_QUEUE_URL}"}
          ]
        }
```

**Variables provided**:

```hcl
cirrus_params = {
  CIRRUS_PREFIX            = "my-deployment"
  CIRRUS_PROCESS_QUEUE_URL = "https://sqs.us-east-1.amazonaws.com/123/queue"
  # ... other Cirrus parameters
}

definitions_variables = {
  shared = {
    ecr_registry    = "123456789.dkr.ecr.us-east-1.amazonaws.com"
    processor_repo  = "cirrus-processor"
  }
  batch-processor = {
    image_tag   = "v2.1.0"
    task_memory = "4096"
  }
}
```

**Resulting HCL output** (`module.workflow_definitions.defs_all["batch-processor"]`):

```hcl
{
  name                   = "batch-processor"
  state_machine_filepath = "workflows/batch-processor/state-machine.json"
  tasks = [
    {
      name = "process-task"
      type = "batch"
      batch = {
        compute_name = "my-deployment-compute"
        container_properties = jsonencode({
          image = "123456789.dkr.ecr.us-east-1.amazonaws.com/cirrus-processor:v2.1.0"
          resourceRequirements = [
            { type = "VCPU", value = "2" },
            { type = "MEMORY", value = "4096" }
          ]
          environment = [
            { name = "CIRRUS_QUEUE", value = "https://sqs.us-east-1.amazonaws.com/123/queue" }
          ]
        })
      }
    }
  ]
}
```

The module templates YAML with variables organized as namespaces. The `builtin` namespace is automatically populated from Cirrus parameters. All other namespaces come from `definitions_variables` and are globally available to all definitions. Common conventions include using `shared` for cross-definition values and definition-specific namespaces for per-definition configuration, though neither are enforced.

---

## Reference

<!-- BEGIN_TF_DOCS -->
### Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.13.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 6.0.0 |

### Providers

| Name | Version |
|------|---------|
| <a name="provider_terraform"></a> [terraform](#provider\_terraform) | n/a |

### Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_cirrus_params"></a> [cirrus\_params](#input\_cirrus\_params) | Map of Cirrus deployment parameters from SSM.<br/>These parameters are made available as builtin variables during YAML templating.<br/><br/>The module does not directly reference specific keys; it passes all parameters<br/>through to the YAML templates. Common keys include:<br/>  - CIRRUS\_PREFIX<br/>  - CIRRUS\_PAYLOAD\_BUCKET<br/>  - CIRRUS\_DATA\_BUCKET<br/>  - CIRRUS\_PROCESS\_QUEUE\_URL<br/>  - CIRRUS\_PROCESS\_QUEUE\_ARN<br/>  - CIRRUS\_WORKFLOW\_EVENT\_TOPIC\_ARN<br/>  - CIRRUS\_PUBLISH\_TOPIC\_ARN<br/>  - CIRRUS\_LOG\_LEVEL<br/>  - CIRRUS\_STATE\_DB<br/>  - CIRRUS\_PRE\_BATCH\_LAMBDA\_ARN<br/>  - CIRRUS\_POST\_BATCH\_LAMBDA\_ARN<br/>  ... | `map(string)` | n/a | yes |
| <a name="input_definitions_dir"></a> [definitions\_dir](#input\_definitions\_dir) | Relative path from the root module to the directory containing definition.yaml files.<br/>The module will recursively search for all definition.yaml files within this directory.<br/>Set to null or empty string to skip loading (returns empty map). | `string` | `null` | no |
| <a name="input_definitions_variables"></a> [definitions\_variables](#input\_definitions\_variables) | User-defined variables for templating definition files.<br/><br/>Structure is flexible and up to you. Common patterns:<br/>  - "shared" for cross-definition values (convention, not reserved)<br/>  - Namespaces matching definition names<br/>  - Any nested structure you prefer<br/><br/>Example:<br/>  definitions\_variables = {<br/>    shared = {<br/>      api-url = "https://api.example.com"  # Cross-definition vars<br/>    }<br/>    my-definition = {<br/>      image-tag = "v1.0"                   # Per-definition vars<br/>    }<br/>  }<br/><br/>The 'builtin' namespace is automatically populated from cirrus\_params. | `any` | `{}` | no |

### Outputs

| Name | Description |
|------|-------------|
| <a name="output_as_hcl"></a> [as\_hcl](#output\_as\_hcl) | Map of loaded definitions, keyed by the definition name.<br/>Each value is the fully templated and parsed YAML definition as an HCL object. |
| <a name="output_loader_results"></a> [loader\_results](#output\_loader\_results) | Results from the definition loader; definition paths keyed by name. |
| <a name="output_vars_all"></a> [vars\_all](#output\_vars\_all) | Map of all variables used during definition templating, including resolved<br/>builtin values from cirrus-core. |
<!-- END_TF_DOCS -->
