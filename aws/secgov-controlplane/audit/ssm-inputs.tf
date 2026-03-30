# =============================================================================
# SSM Parameter Store - Read Dependencies from Previous Pipelines
# =============================================================================
# This file reads configuration values that were written by upstream pipelines
# (EKS, Aurora) to enable loose coupling between deployment stages.
# =============================================================================

# Note: ssm_prefix is defined in locals.tf

# -----------------------------------------------------------------------------
# EKS Cluster Configuration (from EKS pipeline)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "eks_cluster_name" {
  name = "${local.ssm_prefix}/eks/cluster_name"
}

data "aws_ssm_parameter" "eks_cluster_endpoint" {
  name = "${local.ssm_prefix}/eks/cluster_endpoint"
}

# -----------------------------------------------------------------------------
# Aurora/PostgreSQL Configuration (from Aurora pipeline)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "aurora_endpoint" {
  count = var.use_aurora_ssm ? 1 : 0
  name  = "${local.ssm_prefix}/aurora/cluster_endpoint"
}

# -----------------------------------------------------------------------------
# Local Variables - Resolved Values from SSM
# -----------------------------------------------------------------------------
locals {
  # EKS Configuration
  eks_cluster_name     = data.aws_ssm_parameter.eks_cluster_name.value
  eks_cluster_endpoint = data.aws_ssm_parameter.eks_cluster_endpoint.value

  # Aurora Configuration (optional SSM override)
  aurora_endpoint = var.use_aurora_ssm ? data.aws_ssm_parameter.aurora_endpoint[0].value : var.aurora_endpoint
}
