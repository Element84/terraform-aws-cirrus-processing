data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  current_account = data.aws_caller_identity.current.account_id
  current_region  = data.aws_region.current.id

  # Base name for compute resources
  compute_base_name = "${var.resource_prefix}-${var.compute_config.name}"

  # IAM role names: base + role-type + region, with hash if > 64 chars
  # IAM is global, so region ensures multi-region uniqueness
  ec2_role_full_name   = "${local.compute_base_name}-ec2-${local.current_region}"
  spot_role_full_name  = "${local.compute_base_name}-spot-${local.current_region}"
  batch_role_full_name = "${local.compute_base_name}-batch-${local.current_region}"

  ec2_role_name = (
    length(local.ec2_role_full_name) <= 64
    ? local.ec2_role_full_name
    : "${substr(local.ec2_role_full_name, 0, 55)}-${substr(md5(local.ec2_role_full_name), 0, 8)}"
  )
  spot_role_name = (
    length(local.spot_role_full_name) <= 64
    ? local.spot_role_full_name
    : "${substr(local.spot_role_full_name, 0, 55)}-${substr(md5(local.spot_role_full_name), 0, 8)}"
  )
  batch_role_name = (
    length(local.batch_role_full_name) <= 64
    ? local.batch_role_full_name
    : "${substr(local.batch_role_full_name, 0, 55)}-${substr(md5(local.batch_role_full_name), 0, 8)}"
  )

  # Is the compute environment Fargate-based?
  is_fargate = startswith(var.compute_config.compute_environment.compute_resources.type, "FARGATE")

  # Is the compute environment Spot-based?
  is_spot = endswith(var.compute_config.compute_environment.compute_resources.type, "SPOT")

  # Only create instance profile for non-Fargate environments
  create_instance_profile = !local.is_fargate

  # Only create Spot fleet role for EC2 Spot environments
  create_spot_fleet_role = local.is_spot && !local.is_fargate

  # Only create launch template if provided and not Fargate
  create_launch_template = !local.is_fargate && var.compute_config.launch_template != null

  # Batch update_policy requires service-linked role (non-Fargate only)
  use_service_linked_role = !local.is_fargate && var.compute_config.compute_environment.update_policy != null

  # Create fair share policy if job queue config includes it
  create_fair_share_policy = try(var.compute_config.job_queue.fair_share_policy, null) != null

  # Tags for all compute resources
  compute_base_tags = merge(
    var.common_tags,
    {
      "cirrus:processing-module" = "compute"
      "cirrus:compute-name"      = var.compute_config.name
    }
  )
}


# =============================================================================
# IAM -- EC2 INSTANCE PROFILE (for non-Fargate)
# =============================================================================

data "aws_iam_policy_document" "ec2_assume_role" {
  count = local.create_instance_profile ? 1 : 0

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.current_account]
    }
  }
}

resource "aws_iam_role" "ec2" {
  count = local.create_instance_profile ? 1 : 0

  name               = local.ec2_role_name
  description        = "EC2 instance role for compute '${var.compute_config.name}'"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume_role[0].json
  tags               = local.compute_base_tags
}

resource "aws_iam_role_policy_attachment" "ec2_ecs" {
  count = local.create_instance_profile ? 1 : 0

  role       = aws_iam_role.ec2[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEC2ContainerServiceforEC2Role"
}

resource "aws_iam_role_policy_attachment" "ec2_ssm" {
  count = local.create_instance_profile ? 1 : 0

  role       = aws_iam_role.ec2[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ec2" {
  count = local.create_instance_profile ? 1 : 0

  name = local.ec2_role_name
  role = aws_iam_role.ec2[0].name
}


# =============================================================================
# IAM -- SPOT FLEET ROLE (for EC2 Spot)
# =============================================================================

data "aws_iam_policy_document" "spot_fleet_assume_role" {
  count = local.create_spot_fleet_role ? 1 : 0

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["spotfleet.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.current_account]
    }
  }
}

resource "aws_iam_role" "spot_fleet" {
  count = local.create_spot_fleet_role ? 1 : 0

  name               = local.spot_role_name
  description        = "Spot Fleet role for compute '${var.compute_config.name}'"
  assume_role_policy = data.aws_iam_policy_document.spot_fleet_assume_role[0].json
  tags               = local.compute_base_tags
}

resource "aws_iam_role_policy_attachment" "spot_fleet" {
  count = local.create_spot_fleet_role ? 1 : 0

  role       = aws_iam_role.spot_fleet[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEC2SpotFleetTaggingRole"
}


# =============================================================================
# BATCH SERVICE ROLE
# =============================================================================

data "aws_iam_policy_document" "batch_service_assume_role" {
  count = local.use_service_linked_role ? 0 : 1

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["batch.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.current_account]
    }
  }
}

resource "aws_iam_role" "batch_service" {
  count = local.use_service_linked_role ? 0 : 1

  name               = local.batch_role_name
  description        = "Batch service role for compute '${var.compute_config.name}'"
  assume_role_policy = data.aws_iam_policy_document.batch_service_assume_role[0].json
  tags               = local.compute_base_tags
}

resource "aws_iam_role_policy_attachment" "batch_service" {
  count = local.use_service_linked_role ? 0 : 1

  role       = aws_iam_role.batch_service[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBatchServiceRole"
}

# Wait for IAM policy to propagate before creating compute environment
# AWS IAM has eventual consistency - policies can take time to propagate globally
# Compute environment creations have a tendency to error on the first try otherwise
resource "time_sleep" "batch_service_iam_propagation" {
  count = local.use_service_linked_role ? 0 : 1

  depends_on = [
    aws_iam_role_policy_attachment.batch_service,
  ]

  create_duration = "30s"
}

# Service-linked role for Batch (required for update_policy)
# This module assumes it already exists and fails out otherwise
data "aws_iam_role" "batch_service_linked" {
  count = local.use_service_linked_role ? 1 : 0

  name = "AWSServiceRoleForBatch"
}


# =============================================================================
# EC2 LAUNCH TEMPLATE (optional, for non-Fargate)
# =============================================================================

resource "aws_launch_template" "this" {
  count = local.create_launch_template ? 1 : 0

  name_prefix   = "${local.compute_base_name}-lt-"
  ebs_optimized = var.compute_config.launch_template.ebs_optimized
  user_data     = var.compute_config.launch_template.user_data != null ? base64encode(var.compute_config.launch_template.user_data) : null

  metadata_options {
    http_tokens   = "required"
    http_endpoint = "enabled"
  }

  dynamic "block_device_mappings" {
    for_each = coalesce(var.compute_config.launch_template.block_device_mappings, [])
    content {
      device_name = block_device_mappings.value.device_name
      dynamic "ebs" {
        for_each = block_device_mappings.value.ebs != null ? [block_device_mappings.value.ebs] : []
        content {
          volume_size           = ebs.value.volume_size
          volume_type           = ebs.value.volume_type
          delete_on_termination = ebs.value.delete_on_termination
          encrypted             = ebs.value.encrypted
        }
      }
    }
  }

  tag_specifications {
    resource_type = "instance"
    tags          = local.compute_base_tags
  }

  tag_specifications {
    resource_type = "volume"
    tags          = local.compute_base_tags
  }
}


# =============================================================================
# BATCH COMPUTE ENVIRONMENT
# =============================================================================

data "aws_subnet" "compute" {
  for_each = toset(var.vpc_subnet_ids)
  id       = each.value
}

locals {
  # Check whether the specified subnets allow public IPv4 assignment on launch
  can_get_public_ipv4s = alltrue([for s in data.aws_subnet.compute : s.map_public_ip_on_launch])
}

resource "aws_batch_compute_environment" "this" {
  name_prefix  = "${local.compute_base_name}-"
  service_role = local.use_service_linked_role ? data.aws_iam_role.batch_service_linked[0].arn : aws_iam_role.batch_service[0].arn
  type         = var.compute_config.compute_environment.type
  state        = var.compute_config.compute_environment.state

  compute_resources {
    type      = var.compute_config.compute_environment.compute_resources.type
    max_vcpus = var.compute_config.compute_environment.compute_resources.max_vcpus
    min_vcpus = var.compute_config.compute_environment.compute_resources.min_vcpus

    subnets            = var.vpc_subnet_ids
    security_group_ids = var.vpc_security_group_ids

    # EC2-only settings
    allocation_strategy = !local.is_fargate ? var.compute_config.compute_environment.compute_resources.allocation_strategy : null
    instance_type       = !local.is_fargate ? var.compute_config.compute_environment.compute_resources.instance_type : null
    tags                = !local.is_fargate ? local.compute_base_tags : null
    bid_percentage      = local.is_spot && !local.is_fargate ? var.compute_config.compute_environment.compute_resources.bid_percentage : null
    instance_role       = local.create_instance_profile ? aws_iam_instance_profile.ec2[0].arn : null
    spot_iam_fleet_role = local.create_spot_fleet_role ? aws_iam_role.spot_fleet[0].arn : null

    dynamic "ec2_configuration" {
      for_each = (
        !local.is_fargate && var.compute_config.compute_environment.compute_resources.ec2_configuration != null
        ? [var.compute_config.compute_environment.compute_resources.ec2_configuration]
        : []
      )
      content {
        image_id_override = ec2_configuration.value.image_id_override
        image_type        = ec2_configuration.value.image_type
      }
    }

    dynamic "launch_template" {
      for_each = local.create_launch_template ? [1] : []
      content {
        launch_template_id = aws_launch_template.this[0].id
        # Use explicit version instead of $Latest so Terraform detects changes
        # and recreates the compute environment when the launch template updates
        version = tostring(aws_launch_template.this[0].latest_version)
      }
    }
  }

  dynamic "update_policy" {
    for_each = var.compute_config.compute_environment.update_policy != null ? [var.compute_config.compute_environment.update_policy] : []
    content {
      job_execution_timeout_minutes = update_policy.value.job_execution_timeout_minutes
      terminate_jobs_on_update      = update_policy.value.terminate_jobs_on_update
    }
  }

  tags = local.compute_base_tags

  lifecycle {
    create_before_destroy = true
    ignore_changes        = [compute_resources[0].desired_vcpus]

    precondition {
      # Ensure instances launched in public subnets can be assigned public IPv4s.
      # Subnets are provided to this module, so we can't provision correct resources, only raise errors.
      condition     = !var.vpc_subnet_ids_are_public || local.can_get_public_ipv4s
      error_message = "All compute subnets must have map_public_ip_on_launch enabled when using public subnets."
    }
  }

  depends_on = [
    time_sleep.batch_service_iam_propagation,
    aws_iam_role_policy_attachment.batch_service,
    aws_iam_role_policy_attachment.ec2_ecs,
    aws_iam_role_policy_attachment.spot_fleet,
  ]
}


# =============================================================================
# BATCH SCHEDULING POLICY (optional, for fair share)
# =============================================================================

resource "aws_batch_scheduling_policy" "this" {
  count = local.create_fair_share_policy ? 1 : 0

  name = "${var.resource_prefix}-${var.compute_config.name}"

  fair_share_policy {
    compute_reservation = var.compute_config.job_queue.fair_share_policy.compute_reservation
    share_decay_seconds = var.compute_config.job_queue.fair_share_policy.share_decay_seconds

    dynamic "share_distribution" {
      for_each = var.compute_config.job_queue.fair_share_policy.share_distributions
      content {
        share_identifier = share_distribution.value.share_identifier
        weight_factor    = share_distribution.value.weight_factor
      }
    }
  }

  tags = local.compute_base_tags
}


# =============================================================================
# BATCH JOB QUEUE
# =============================================================================

resource "aws_batch_job_queue" "this" {
  name     = "${var.resource_prefix}-${var.compute_config.name}"
  state    = try(var.compute_config.job_queue.state, "ENABLED")
  priority = 1

  scheduling_policy_arn = local.create_fair_share_policy ? aws_batch_scheduling_policy.this[0].arn : null

  compute_environment_order {
    order               = 1
    compute_environment = aws_batch_compute_environment.this.arn
  }

  tags = local.compute_base_tags
}
