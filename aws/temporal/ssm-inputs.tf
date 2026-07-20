# =============================================================================
# SSM Parameter Store - Read Dependencies from Previous Pipelines
# =============================================================================
# This file reads configuration values that were written by upstream pipelines
# (EKS, Aurora, ALB, Keycloak) to enable loose coupling between deployment stages.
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
# ALB Configuration (from EKS pipeline) - Optional, guarded by enable_alb_integration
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
# Aurora/PostgreSQL Configuration (from Aurora pipeline)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "aurora_endpoint" {
  name = "${local.ssm_prefix}/aurora/cluster_endpoint"
}

data "aws_ssm_parameter" "aurora_database_name" {
  count = var.use_aurora_ssm ? 1 : 0
  name  = "${local.ssm_prefix}/aurora/database_name"
}

# -----------------------------------------------------------------------------
# Keycloak Configuration (from Keycloak pipeline)
# -----------------------------------------------------------------------------
# These parameters are required for the keycloak/keycloak provider to create
# the Temporal OIDC client. The Keycloak pipeline stores these values in SSM.
# -----------------------------------------------------------------------------

data "aws_ssm_parameter" "keycloak_external_url" {
  name = "${local.ssm_prefix}/keycloak/external_url"
}

data "aws_ssm_parameter" "keycloak_admin_user" {
  name            = "${local.ssm_prefix}/keycloak/admin_user"
  with_decryption = true
}

# NOTE: keycloak_admin_password is passed via variable from pipeline secrets
# to avoid storing sensitive credentials in SSM that could be accessed by other services

data "aws_ssm_parameter" "keycloak_realm_name" {
  name = "${local.ssm_prefix}/keycloak/realm_name"
}

data "aws_ssm_parameter" "keycloak_realm_url" {
  count = var.use_keycloak_ssm ? 1 : 0
  name  = "${local.ssm_prefix}/keycloak/realm_url"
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
# Local Variables - Resolved Values from SSM
# -----------------------------------------------------------------------------
locals {
  # EKS Configuration
  eks_cluster_name      = data.aws_ssm_parameter.eks_cluster_name.value
  eks_cluster_endpoint  = data.aws_ssm_parameter.eks_cluster_endpoint.value
  eks_oidc_provider_arn = data.aws_ssm_parameter.eks_oidc_provider_arn.value
  eks_oidc_provider_url = data.aws_ssm_parameter.eks_oidc_provider_url.value

  # Extract OIDC issuer ID from the ARN for IAM role trust policy
  oidc_issuer_id = replace(local.eks_oidc_provider_url, "https://", "")

  # VPC Configuration
  vpc_id = data.aws_ssm_parameter.vpc_id.value

  # ALB Configuration (optional - only if enable_alb_integration is true)
  alb_https_listener_arn = var.enable_alb_integration ? data.aws_ssm_parameter.alb_https_listener_arn[0].value : ""
  autoscaling_group_name = var.enable_alb_integration ? data.aws_ssm_parameter.autoscaling_group_name[0].value : ""

  # Aurora Configuration (optional SSM override)
  aurora_endpoint = var.use_aurora_ssm ? data.aws_ssm_parameter.aurora_endpoint.value : var.postgresql_host

  # =============================================================================
  # Keycloak Provider Configuration
  # Used by keycloak/keycloak provider to create Temporal OIDC client
  # NOTE: keycloak_admin_password comes from variable (pipeline secrets)
  # =============================================================================
  keycloak_external_url   = data.aws_ssm_parameter.keycloak_external_url.value
  keycloak_admin_user     = data.aws_ssm_parameter.keycloak_admin_user.value
  keycloak_admin_password = var.keycloak_admin_password
  keycloak_realm_name     = data.aws_ssm_parameter.keycloak_realm_name.value

  # =============================================================================
  # Dynamic URL Derivation
  # Priority: 1) Explicit variable, 2) SSM parameter
  # Pattern: https://{subdomain_name}.{domain_name}/temporal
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
  
  # Temporal external URL for SSO callbacks and external access
  temporal_external_url = local.resolved_domain_name != "" ? "${local.environment_base_url}/temporal" : ""

  # Keycloak realm URL for OIDC configuration
  # Priority: 1) SSM parameter, 2) explicit variable, 3) derived from domain_name
  keycloak_realm_url = (
    var.use_keycloak_ssm
    ? data.aws_ssm_parameter.keycloak_realm_url[0].value
    : (var.keycloak_realm_url != "" 
       ? var.keycloak_realm_url 
       : (local.resolved_domain_name != "" 
          ? "${local.environment_base_url}/keycloak/realms/${local.keycloak_realm_name}" 
          : ""))
  )
  
  # SSO Callback URL for Temporal (derived from external URL)
  temporal_sso_callback_url = local.temporal_external_url != "" ? "${local.temporal_external_url}/auth/sso/callback" : ""
}
