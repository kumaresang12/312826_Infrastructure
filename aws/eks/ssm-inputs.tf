# =============================================================================
# SSM Parameter Store - Read Dependencies from Previous Pipelines
# =============================================================================
# This file reads configuration values that were written by upstream pipelines
# (Network pipeline) to enable loose coupling between deployment stages.
# =============================================================================

# -----------------------------------------------------------------------------
# Local Variables for SSM Paths
# -----------------------------------------------------------------------------
locals {
  ssm_prefix = "/riai/${var.environment_name}"
}

# -----------------------------------------------------------------------------
# Network Configuration (from Network pipeline)
# These values are REQUIRED and must be populated by the network pipeline
# before running the EKS pipeline.
# -----------------------------------------------------------------------------

# VPC Configuration
data "aws_ssm_parameter" "vpc_id" {
  name = "${local.ssm_prefix}/network/vpc_id"
}

data "aws_ssm_parameter" "vpc_cidr" {
  name = "${local.ssm_prefix}/network/vpc_cidr"
}

# EKS Subnets (private subnets for worker nodes)
data "aws_ssm_parameter" "eks_subnet_ids" {
  name = "${local.ssm_prefix}/network/eks_subnet_ids"
}

# SQL Subnets (private subnets for Aurora)
data "aws_ssm_parameter" "sql_subnet_ids" {
  name = "${local.ssm_prefix}/network/sql_subnet_ids"
}

# Gateway Subnets (public subnets)
data "aws_ssm_parameter" "gateway_subnet_ids" {
  name = "${local.ssm_prefix}/network/gateway_subnet_ids"
}

# -----------------------------------------------------------------------------
# Local Variables - Resolved Values from SSM
# -----------------------------------------------------------------------------
locals {
  # Network Configuration from SSM
  resolved_vpc_id   = data.aws_ssm_parameter.vpc_id.value
  resolved_vpc_cidr = data.aws_ssm_parameter.vpc_cidr.value
  
  # Subnet IDs - Parse from SSM (comma-separated)
  resolved_eks_subnet_ids     = split(",", data.aws_ssm_parameter.eks_subnet_ids.value)
  resolved_sql_subnet_ids     = split(",", data.aws_ssm_parameter.sql_subnet_ids.value)
  resolved_gateway_subnet_ids = split(",", data.aws_ssm_parameter.gateway_subnet_ids.value)
}
