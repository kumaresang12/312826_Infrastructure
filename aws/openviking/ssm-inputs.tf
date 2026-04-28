# =============================================================================
# SSM Parameter Store - Read Dependencies from Previous Pipelines
# =============================================================================
# This file reads configuration values that were written by upstream pipelines
# (EKS, Aurora, ALB) to enable loose coupling between deployment stages.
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

data "aws_ssm_parameter" "eks_oidc_provider_arn" {
  name = "${local.ssm_prefix}/eks/oidc_provider_arn"
}

data "aws_ssm_parameter" "eks_oidc_provider_url" {
  name = "${local.ssm_prefix}/eks/oidc_provider_url"
}

# -----------------------------------------------------------------------------
# VPC Configuration (from EKS pipeline)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "vpc_id" {
  name = "${local.ssm_prefix}/vpc/id"
}

# -----------------------------------------------------------------------------
# ALB Configuration (from EKS pipeline) - Optional
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "alb_https_listener_arn" {
  count = var.enable_alb_integration ? 1 : 0
  name  = "${local.ssm_prefix}/alb/https_listener_arn"
}

data "aws_ssm_parameter" "autoscaling_group_name" {
  count = var.enable_alb_integration ? 1 : 0
  name  = "${local.ssm_prefix}/autoscaling/group_name"
}

# -----------------------------------------------------------------------------
# Dynamic URL Configuration (from Foundation pipeline)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "domain_name" {
  count = var.use_ssm_domain && var.domain_name == "" ? 1 : 0
  name  = "${local.ssm_prefix}/environment/domain_name"
}

data "aws_ssm_parameter" "environment_base_url" {
  count = var.use_ssm_domain && var.domain_name == "" ? 1 : 0
  name  = "${local.ssm_prefix}/environment/base_url"
}

# -----------------------------------------------------------------------------
# API Keys from SSM (Optional)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "root_api_key" {
  count           = var.use_secrets_from_ssm ? 1 : 0
  name            = "${local.ssm_prefix}/openviking/root_api_key"
  with_decryption = true
}

data "aws_ssm_parameter" "embedding_api_key" {
  count           = var.use_secrets_from_ssm ? 1 : 0
  name            = "${local.ssm_prefix}/openviking/embedding_api_key"
  with_decryption = true
}

data "aws_ssm_parameter" "vlm_api_key" {
  count           = var.use_secrets_from_ssm ? 1 : 0
  name            = "${local.ssm_prefix}/openviking/vlm_api_key"
  with_decryption = true
}

# -----------------------------------------------------------------------------
# Local Variables - Resolved Values from SSM
# -----------------------------------------------------------------------------
locals {
  # EKS Configuration
  eks_cluster_name     = data.aws_ssm_parameter.eks_cluster_name.value
  eks_cluster_endpoint = data.aws_ssm_parameter.eks_cluster_endpoint.value
  eks_oidc_provider_arn = data.aws_ssm_parameter.eks_oidc_provider_arn.value
  eks_oidc_provider_url = data.aws_ssm_parameter.eks_oidc_provider_url.value

  # Extract OIDC issuer ID from the ARN for IAM role trust policy
  oidc_issuer_id = replace(local.eks_oidc_provider_url, "https://", "")

  # VPC Configuration
  vpc_id = data.aws_ssm_parameter.vpc_id.value

  # ALB Configuration (optional)
  alb_https_listener_arn = var.enable_alb_integration ? data.aws_ssm_parameter.alb_https_listener_arn[0].value : ""
  autoscaling_group_name = var.enable_alb_integration ? data.aws_ssm_parameter.autoscaling_group_name[0].value : ""

  # =============================================================================
  # Dynamic URL Derivation
  # Priority: 1) Explicit variable, 2) SSM parameter
  # Pattern: https://{environment_name}.{domain_name}/openviking
  # =============================================================================

  # Resolve domain_name from variable or SSM
  resolved_domain_name = (
    var.domain_name != ""
    ? var.domain_name
    : (var.use_ssm_domain ? try(data.aws_ssm_parameter.domain_name[0].value, "") : "")
  )

  # URL protocol based on enable_https setting
  url_protocol = var.enable_https ? "https" : "http"

  # Base URL for the environment (e.g., https://devops03.app-coe.com)
  environment_base_url = (
    local.resolved_domain_name != ""
    ? "${local.url_protocol}://${var.environment_name}.${local.resolved_domain_name}"
    : ""
  )

  # OpenViking external URL for API access
  openviking_external_url = local.resolved_domain_name != "" ? "${local.environment_base_url}/openviking" : ""

  # =============================================================================
  # API Keys Resolution
  # Priority: 1) SSM, 2) Variable
  # =============================================================================
  resolved_root_api_key = (
    var.use_secrets_from_ssm
    ? try(data.aws_ssm_parameter.root_api_key[0].value, var.root_api_key)
    : var.root_api_key
  )

  resolved_embedding_api_key = (
    var.use_secrets_from_ssm
    ? try(data.aws_ssm_parameter.embedding_api_key[0].value, var.embedding_api_key)
    : var.embedding_api_key
  )

  resolved_vlm_api_key = (
    var.use_secrets_from_ssm
    ? try(data.aws_ssm_parameter.vlm_api_key[0].value, var.vlm_api_key)
    : var.vlm_api_key
  )
}
