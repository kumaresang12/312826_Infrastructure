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

# Subdomain from Foundation (for external URLs)
# Always read from SSM when SSM is enabled - independent of domain_name source
# This supports Blue-Green deployments where subdomain_name != environment_name
data "aws_ssm_parameter" "subdomain_name" {
  count = var.use_ssm_domain ? 1 : 0
  name  = "${local.ssm_prefix}/environment/subdomain_name"
}

# -----------------------------------------------------------------------------
# ALB Configuration (for OPA Management app ingress)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "alb_https_listener_arn" {
  count = var.enable_opa_management ? 1 : 0
  name  = "${local.ssm_prefix}/alb/https_listener_arn"
}

data "aws_ssm_parameter" "nginx_ingress_target_group_arn" {
  count = var.enable_opa_management ? 1 : 0
  name  = "${local.ssm_prefix}/nginx_ingress/target_group_arn"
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
  
  # =============================================================================
  # Dynamic URL Derivation
  # Priority: 1) Explicit variable, 2) SSM parameter
  # Pattern: https://{subdomain_name}.{domain_name}/opa
  # =============================================================================
  
  # Resolve domain_name from variable or SSM
  resolved_domain_name = (
    var.domain_name != "" 
    ? var.domain_name 
    : (var.use_ssm_domain ? try(data.aws_ssm_parameter.domain_name[0].value, "") : "")
  )
  
  # Subdomain for external URLs (from Foundation SSM, defaults to environment_name)
  subdomain_name = try(data.aws_ssm_parameter.subdomain_name[0].value, var.environment_name)
  
  # URL protocol based on enable_https setting
  url_protocol = var.enable_https ? "https" : "http"
  
  # Base URL for the environment (e.g., https://devops18.app-coe.com)
  environment_base_url = (
    local.resolved_domain_name != ""
    ? "${local.url_protocol}://${local.subdomain_name}.${local.resolved_domain_name}"
    : ""
  )
  
  # OPA external URL for API access
  opa_external_url = local.resolved_domain_name != "" ? "${local.environment_base_url}/opa" : ""

  # ALB Integration (for OPA Management app)
  alb_https_listener_arn        = var.enable_opa_management ? data.aws_ssm_parameter.alb_https_listener_arn[0].value : ""
  nginx_ingress_target_group_arn = var.enable_opa_management ? data.aws_ssm_parameter.nginx_ingress_target_group_arn[0].value : ""
}
