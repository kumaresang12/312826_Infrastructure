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
  ssm_prefix = "/${var.environment_name}/riai"
}

# -----------------------------------------------------------------------------
# Network Configuration (from Network pipeline)
# These values are REQUIRED and must be populated by the network pipeline
# before running the Aurora pipeline.
# -----------------------------------------------------------------------------

# VPC Configuration
data "aws_ssm_parameter" "vpc_id" {
  name = "${local.ssm_prefix}/network/vpc_id"
}

data "aws_ssm_parameter" "vpc_cidr" {
  name = "${local.ssm_prefix}/network/vpc_cidr"
}

# SQL Subnets (private subnets for Aurora)
data "aws_ssm_parameter" "sql_subnet_ids" {
  name = "${local.ssm_prefix}/network/sql_subnet_ids"
}

# -----------------------------------------------------------------------------
# Local Variables - Resolved Values from SSM
# -----------------------------------------------------------------------------
locals {
  # Network Configuration from SSM
  resolved_vpc_id   = data.aws_ssm_parameter.vpc_id.value
  resolved_vpc_cidr = data.aws_ssm_parameter.vpc_cidr.value
  
  # Subnet IDs - Parse from SSM (comma-separated)
  resolved_sql_subnet_ids = split(",", data.aws_ssm_parameter.sql_subnet_ids.value)
}
