# =============================================================================
# SSM Parameter Store - Read Dependencies from Previous Pipelines
# =============================================================================
# This file reads configuration values that were written by upstream pipelines
# (Foundation/EKS) to enable loose coupling between deployment stages.
# =============================================================================

# Note: ssm_prefix is defined in locals.tf

# -----------------------------------------------------------------------------
# EKS Cluster Configuration (from Foundation pipeline)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "eks_cluster_name" {
  name = "${local.ssm_prefix}/eks/cluster_name"
}

data "aws_ssm_parameter" "eks_cluster_endpoint" {
  name = "${local.ssm_prefix}/eks/cluster_endpoint"
}

data "aws_ssm_parameter" "eks_oidc_provider_arn" {
  name = "${local.ssm_prefix}/eks/oidc_provider_arn"
}

data "aws_ssm_parameter" "eks_oidc_provider_url" {
  name = "${local.ssm_prefix}/eks/oidc_provider_url"
}

# -----------------------------------------------------------------------------
# VPC Configuration (from Foundation pipeline)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "vpc_id" {
  name = "${local.ssm_prefix}/vpc/id"
}

# -----------------------------------------------------------------------------
# Local Variables - Resolved Values from SSM
# -----------------------------------------------------------------------------
locals {
  # EKS Configuration
  eks_cluster_name      = data.aws_ssm_parameter.eks_cluster_name.value
  eks_cluster_endpoint  = data.aws_ssm_parameter.eks_cluster_endpoint.value
  eks_oidc_provider_arn = data.aws_ssm_parameter.eks_oidc_provider_arn.value
  eks_oidc_provider_url = data.aws_ssm_parameter.eks_oidc_provider_url.value

  # Extract OIDC issuer ID from the URL for IAM role trust policy
  oidc_issuer_id = replace(local.eks_oidc_provider_url, "https://", "")

  # VPC Configuration
  vpc_id = data.aws_ssm_parameter.vpc_id.value
}
