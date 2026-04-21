variable "resource_prefix" {
  description = "String prefix for all named resources."
  type        = string
  nullable    = false
}

variable "aws_region" {
  description = "AWS region for deployment."
  type        = string
  default     = "us-west-2"
}

variable "vpc_subnet_ids" {
  description = "VPC subnet IDs for Lambda functions. If null, auto-discovered via vpc-data module."
  type        = list(string)
  default     = null
}

variable "vpc_security_group_ids" {
  description = "VPC security group IDs for Lambda functions. If null, auto-discovered via vpc-data module."
  type        = list(string)
  default     = null
}

variable "project_name" {
  description = "Project name for Cirrus deployment."
  type        = string
  nullable    = false
}

variable "environment" {
  description = "Environment name for Cirrus deployment."
  type        = string
  nullable    = false
}

variable "vpc_id" {
  description = "VPC ID for Cirrus deployment. If null, auto-discovered via vpc-data module."
  type        = string
  default     = null
}

variable "cirrus_inputs" {
  description = "Inputs for the cirrus-core module to facilitate integration testing."
  type        = any
  nullable    = false
}
