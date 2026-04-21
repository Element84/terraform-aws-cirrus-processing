# Compute Module

Creates AWS Batch compute environment and job queue for Cirrus processing workloads with Batch tasks.

## Overview

1. **Creates IAM roles** for AWS Batch service, EC2 compute instances, and Spot Fleet resources
2. **Provisions compute environment** with specified resource type (EC2, FARGATE, SPOT, FARGATE_SPOT) and vCPU limits
3. **Establishes job queue** linked to the compute environment with optional fair share scheduling
4. **Attaches launch template** for EC2 compute customization when configured

Use this module to provision compute resources for Cirrus workflow task execution. Job queue ARNs are referenced by workflow definitions for Batch job submissions.

These compute resources can and typically should be reused by multiple workflows.

## Architecture

```mermaid
graph TB
    subgraph module["Compute Module"]
        subgraph iam["IAM Roles"]
            batch_role["Batch Service Role"]
            ec2_role["EC2 Instance Profile*"]
            spot_role["Spot Fleet Role*"]
        end

        lt["Launch Template*<br/>- User data<br/>- EBS config"]

        subgraph batch["AWS Batch Resources"]
            ce["Compute Environment<br/>- Type: EC2/Fargate/Spot<br/>- vCPU limits<br/>- Instance types*"]
            sp["Scheduling Policy*<br/>- Fair share config"]
            jq["Job Queue"]
        end
    end

    wf["Workflow Module<br/>(Batch Jobs)"]

    batch_role --> ce
    ec2_role -.-> ce
    spot_role -.-> ce
    lt -.-> ce
    ce --> jq
    sp -.-> jq
    jq -->|Can be used by| wf

    classDef optional stroke-dasharray: 5 5
    class ec2_role,spot_role,lt,sp optional

    style module fill:#f5f5f5,stroke:#999,stroke-width:1px
```

*\* Conditionally created based on compute type and configuration*

---

## Reference

<!-- BEGIN_TF_DOCS -->
### Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.13.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 6.0 |
| <a name="requirement_time"></a> [time](#requirement\_time) | >= 0.9 |

### Providers

| Name | Version |
|------|---------|
| <a name="provider_aws"></a> [aws](#provider\_aws) | >= 6.0 |
| <a name="provider_time"></a> [time](#provider\_time) | >= 0.9 |

### Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_compute_config"></a> [compute\_config](#input\_compute\_config) | Configuration for the compute environment and job queue.<br/><br/>`name`: Identifier for this compute resource set. Must be unique per regional cirrus deployment.<br/><br/>`compute_environment`: Compute environment configuration (required).<br/>- `compute_resources.type`: One of EC2, FARGATE, SPOT, FARGATE\_SPOT<br/>- `compute_resources.max_vcpus`: Maximum vCPUs for the environment<br/>- `compute_resources.min_vcpus`: Minimum vCPUs to maintain (optional, EC2/SPOT only)<br/>- `compute_resources.allocation_strategy`: Allocation strategy for EC2/SPOT instances (optional)<br/>- `compute_resources.bid_percentage`: Maximum percentage of On-Demand price for Spot instances (optional, SPOT only)<br/>- `compute_resources.instance_type`: List of EC2 instance types for the compute environment (optional, EC2/SPOT only)<br/>- `compute_resources.ec2_configuration`: Optional EC2 configuration block<br/>  - `image_id_override`: AMI ID to use instead of the default (optional)<br/>  - `image_type`: Image type for the compute environment, e.g. ECS\_AL2 (optional)<br/>- `state`: Compute environment state - whether the compute environment is executing jobs from the attached queue or idle (default: ENABLED)<br/>- `type`: Compute environment type (default: MANAGED)<br/>- `update_policy`: Optional update policy for controlled job draining<br/><br/>`job_queue`: Optional job queue configuration<br/>- `state`: Job queue state (default: ENABLED)<br/>- `fair_share_policy`: Optional fair share scheduling policy<br/>  - `compute_reservation`: Percentage of resources reserved for high-priority jobs (optional)<br/>  - `share_decay_seconds`: Time in seconds for share state decay (optional)<br/>  - `share_distributions`: List of share distribution configurations (required)<br/>    - `share_identifier`: Identifier for the fair share group (required)<br/>    - `weight_factor`: Weight factor for the share distribution (required)<br/><br/>`launch_template`: Optional EC2 launch template for non-Fargate environments<br/>- `user_data`: User data script to run on instance launch (optional)<br/>- `ebs_optimized`: Whether the instance is optimized for EBS I/O (optional)<br/>- `block_device_mappings`: List of block device mapping configurations (optional)<br/>  - `device_name`: Name of the device to mount (required)<br/>  - `ebs`: EBS volume configuration (optional)<br/>    - `volume_size`: Size of the volume in GiB (optional)<br/>    - `volume_type`: Type of volume, e.g. gp3, io1 (optional)<br/>    - `delete_on_termination`: Whether the volume is deleted on instance termination (optional)<br/>    - `encrypted`: Whether the volume is encrypted (optional) | <pre>object({<br/>    name = string<br/><br/>    # Compute environment settings (required)<br/>    compute_environment = object({<br/>      compute_resources = object({<br/>        type                = string # EC2, FARGATE, SPOT, FARGATE_SPOT<br/>        max_vcpus           = number<br/>        min_vcpus           = optional(number)<br/>        allocation_strategy = optional(string)<br/>        bid_percentage      = optional(number)<br/>        instance_type       = optional(list(string))<br/>        ec2_configuration = optional(object({<br/>          image_id_override = optional(string)<br/>          image_type        = optional(string)<br/>        }))<br/>      })<br/>      state = optional(string, "ENABLED")<br/>      type  = optional(string, "MANAGED")<br/>      update_policy = optional(object({<br/>        job_execution_timeout_minutes = number<br/>        terminate_jobs_on_update      = bool<br/>      }))<br/>    })<br/><br/>    # Job queue settings (optional)<br/>    job_queue = optional(object({<br/>      state = optional(string, "ENABLED")<br/>      fair_share_policy = optional(object({<br/>        compute_reservation = optional(number)<br/>        share_decay_seconds = optional(number)<br/>        share_distributions = list(object({<br/>          share_identifier = string<br/>          weight_factor    = number<br/>        }))<br/>      }))<br/>    }))<br/><br/>    # Launch template for EC2 compute (optional, ignored for Fargate)<br/>    launch_template = optional(object({<br/>      user_data     = optional(string)<br/>      ebs_optimized = optional(bool)<br/>      block_device_mappings = optional(list(object({<br/>        device_name = string<br/>        ebs = optional(object({<br/>          volume_size           = optional(number)<br/>          volume_type           = optional(string)<br/>          delete_on_termination = optional(bool)<br/>          encrypted             = optional(bool)<br/>        }))<br/>      })))<br/>    }))<br/>  })</pre> | n/a | yes |
| <a name="input_resource_prefix"></a> [resource\_prefix](#input\_resource\_prefix) | String prefix for all named resources. | `string` | n/a | yes |
| <a name="input_vpc_security_group_ids"></a> [vpc\_security\_group\_ids](#input\_vpc\_security\_group\_ids) | Security group IDs for compute resources. | `list(string)` | n/a | yes |
| <a name="input_vpc_subnet_ids"></a> [vpc\_subnet\_ids](#input\_vpc\_subnet\_ids) | Subnet IDs for compute resources. | `list(string)` | n/a | yes |
| <a name="input_vpc_subnet_ids_are_public"></a> [vpc\_subnet\_ids\_are\_public](#input\_vpc\_subnet\_ids\_are\_public) | Whether the provided subnets are public. | `bool` | n/a | yes |
| <a name="input_common_tags"></a> [common\_tags](#input\_common\_tags) | Common tags to apply to taggable resources (Batch resources, IAM roles, launch templates). | `map(string)` | `{}` | no |

### Outputs

| Name | Description |
|------|-------------|
| <a name="output_compute"></a> [compute](#output\_compute) | Compute environment outputs for use by workflow module. |
<!-- END_TF_DOCS -->
