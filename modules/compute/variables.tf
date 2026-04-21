variable "resource_prefix" {
  description = "String prefix for all named resources."
  type        = string
  nullable    = false
}

variable "vpc_subnet_ids" {
  description = "Subnet IDs for compute resources."
  type        = list(string)
  nullable    = false

  validation {
    condition     = length(var.vpc_subnet_ids) > 0
    error_message = "At least one subnet ID must be provided to launch compute resources."
  }
}

variable "vpc_subnet_ids_are_public" {
  description = "Whether the provided subnets are public."
  type        = bool
  nullable    = false
}

variable "vpc_security_group_ids" {
  description = "Security group IDs for compute resources."
  type        = list(string)
  nullable    = false

  validation {
    condition     = length(var.vpc_security_group_ids) > 0
    error_message = "At least one security group ID must be provided."
  }
}

variable "compute_config" {
  description = <<-DESCRIPTION
  Configuration for the compute environment and job queue.

  `name`: Identifier for this compute resource set. Must be unique per regional cirrus deployment.

  `compute_environment`: Compute environment configuration (required).
  - `compute_resources.type`: One of EC2, FARGATE, SPOT, FARGATE_SPOT
  - `compute_resources.max_vcpus`: Maximum vCPUs for the environment
  - `compute_resources.min_vcpus`: Minimum vCPUs to maintain (optional, EC2/SPOT only)
  - `compute_resources.allocation_strategy`: Allocation strategy for EC2/SPOT instances (optional)
  - `compute_resources.bid_percentage`: Maximum percentage of On-Demand price for Spot instances (optional, SPOT only)
  - `compute_resources.instance_type`: List of EC2 instance types for the compute environment (optional, EC2/SPOT only)
  - `compute_resources.ec2_configuration`: Optional EC2 configuration block
    - `image_id_override`: AMI ID to use instead of the default (optional)
    - `image_type`: Image type for the compute environment, e.g. ECS_AL2 (optional)
  - `state`: Compute environment state - whether the compute environment is executing jobs from the attached queue or idle (default: ENABLED)
  - `type`: Compute environment type (default: MANAGED)
  - `update_policy`: Optional update policy for controlled job draining

  `job_queue`: Optional job queue configuration
  - `state`: Job queue state (default: ENABLED)
  - `fair_share_policy`: Optional fair share scheduling policy
    - `compute_reservation`: Percentage of resources reserved for high-priority jobs (optional)
    - `share_decay_seconds`: Time in seconds for share state decay (optional)
    - `share_distributions`: List of share distribution configurations (required)
      - `share_identifier`: Identifier for the fair share group (required)
      - `weight_factor`: Weight factor for the share distribution (required)

  `launch_template`: Optional EC2 launch template for non-Fargate environments
  - `user_data`: User data script to run on instance launch (optional)
  - `ebs_optimized`: Whether the instance is optimized for EBS I/O (optional)
  - `block_device_mappings`: List of block device mapping configurations (optional)
    - `device_name`: Name of the device to mount (required)
    - `ebs`: EBS volume configuration (optional)
      - `volume_size`: Size of the volume in GiB (optional)
      - `volume_type`: Type of volume, e.g. gp3, io1 (optional)
      - `delete_on_termination`: Whether the volume is deleted on instance termination (optional)
      - `encrypted`: Whether the volume is encrypted (optional)
  DESCRIPTION

  type = object({
    name = string

    # Compute environment settings (required)
    compute_environment = object({
      compute_resources = object({
        type                = string # EC2, FARGATE, SPOT, FARGATE_SPOT
        max_vcpus           = number
        min_vcpus           = optional(number)
        allocation_strategy = optional(string)
        bid_percentage      = optional(number)
        instance_type       = optional(list(string))
        ec2_configuration = optional(object({
          image_id_override = optional(string)
          image_type        = optional(string)
        }))
      })
      state = optional(string, "ENABLED")
      type  = optional(string, "MANAGED")
      update_policy = optional(object({
        job_execution_timeout_minutes = number
        terminate_jobs_on_update      = bool
      }))
    })

    # Job queue settings (optional)
    job_queue = optional(object({
      state = optional(string, "ENABLED")
      fair_share_policy = optional(object({
        compute_reservation = optional(number)
        share_decay_seconds = optional(number)
        share_distributions = list(object({
          share_identifier = string
          weight_factor    = number
        }))
      }))
    }))

    # Launch template for EC2 compute (optional, ignored for Fargate)
    launch_template = optional(object({
      user_data     = optional(string)
      ebs_optimized = optional(bool)
      block_device_mappings = optional(list(object({
        device_name = string
        ebs = optional(object({
          volume_size           = optional(number)
          volume_type           = optional(string)
          delete_on_termination = optional(bool)
          encrypted             = optional(bool)
        }))
      })))
    }))
  })

  nullable = false
}

variable "common_tags" {
  description = "Common tags to apply to taggable resources (Batch resources, IAM roles, launch templates)."
  type        = map(string)
  default     = {}
}
