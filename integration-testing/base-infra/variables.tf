# =============================================================================
# BASE-INFRA VARIABLES
# =============================================================================
# This module wraps the root module and adds test-specific dependency injection.
# Variables are passed through to the root module with test dependencies merged.
# =============================================================================

variable "aws_region" {
  description = "AWS region for deployment."
  type        = string
  nullable    = false
}

variable "resource_prefix" {
  description = "String prefix for all named resources."
  type        = string
  nullable    = false
}

variable "cirrus_deployment_name" {
  description = "Cirrus deployment name for SSM parameter lookups."
  type        = string
  nullable    = false
}

variable "vpc_subnet_ids" {
  description = "Subnet IDs for compute resources. If null, auto-discovered via vpc-data module."
  type        = list(string)
  default     = null
}

variable "vpc_subnet_ids_are_public" {
  description = "Flag indicating if the provided subnets are public."
  type        = bool
  default     = false
}

variable "vpc_security_group_ids" {
  description = "Security group IDs for compute resources. If null, auto-discovered via vpc-data module."
  type        = list(string)
  default     = null
}

variable "testing__use_public_subnet" {
  description = "Testing-only flag. When true, vpc-data discovers public subnets instead of private."
  type        = bool
  nullable    = false
  default     = false
}

# =============================================================================
# STATE BACKEND CONFIGURATION
# =============================================================================

variable "state_bucket" {
  description = "S3 bucket for Terraform state storage."
  type        = string
  nullable    = false
}

variable "state_key_prefix" {
  description = "S3 key prefix for state files."
  type        = string
  nullable    = false
}

variable "state_region" {
  description = "AWS region of the state S3 bucket."
  type        = string
  nullable    = false
}

# =============================================================================
# DEFINITION DIRECTORIES
# =============================================================================

variable "compute_definitions_dir" {
  description = <<-DESC
    Path to directory containing compute definition.yaml files (relative to base-infra).
    Example: "../tests/0000-smoke-tests/compute"
  DESC
  type        = string
  default     = null
}

variable "workflow_definitions_dir" {
  description = <<-DESC
    Path to directory containing workflow definition.yaml files (relative to base-infra).
    Example: "../tests/0000-smoke-tests/workflows"
  DESC
  type        = string
  default     = null
}

variable "feeder_definitions_dir" {
  description = <<-DESC
    Path to directory containing feeder definition.yaml files (relative to base-infra).
    Example: "../tests/0000-smoke-tests/feeders"
  DESC
  type        = string
  default     = null
}

# =============================================================================
# DEFINITION VARIABLES
# =============================================================================

variable "compute_definitions_variables" {
  description = <<-DESC
    Variables for templating compute definition.yaml files.
    Test dependencies from mock-infra will be automatically merged into the 'shared' namespace.
  DESC
  type        = any
  default     = {}
}

variable "workflow_definitions_variables" {
  description = <<-DESC
    Variables for templating workflow definition.yaml files.
    Test dependencies from mock-infra will be automatically merged into the 'shared' namespace.
  DESC
  type        = any
  default     = {}
}

variable "feeder_definitions_variables" {
  description = <<-DESC
    Variables for templating feeder definition.yaml files.
    Test dependencies from mock-infra will be automatically merged into the 'shared' namespace.
  DESC
  type        = any
  default     = {}
}
