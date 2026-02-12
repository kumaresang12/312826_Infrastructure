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
# ALB Configuration (from EKS pipeline) - Required for Temporal
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "alb_https_listener_arn" {
  name = "${local.ssm_prefix}/alb/https_listener_arn"
}

data "aws_ssm_parameter" "autoscaling_group_name" {
  name = "${local.ssm_prefix}/autoscaling/group_name"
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
# Keycloak Configuration (from Keycloak pipeline) - Optional
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "keycloak_realm_url" {
  count = var.use_keycloak_ssm ? 1 : 0
  name  = "${local.ssm_prefix}/keycloak/realm_url"
}

# Keycloak Temporal Client Secret (from Keycloak realm automation)
# This secret is created by the Keycloak pipeline when it configures the realm
data "aws_ssm_parameter" "keycloak_temporal_client_secret" {
  count = var.use_keycloak_ssm && var.use_keycloak_client_secret_ssm ? 1 : 0
  name  = "${local.ssm_prefix}/keycloak/temporal/client_secret"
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

  # ALB Configuration
  alb_https_listener_arn = data.aws_ssm_parameter.alb_https_listener_arn.value
  autoscaling_group_name = data.aws_ssm_parameter.autoscaling_group_name.value

  # Aurora Configuration (optional SSM override)
  aurora_endpoint = var.use_aurora_ssm ? data.aws_ssm_parameter.aurora_endpoint.value : var.postgresql_host
  
  # =============================================================================
  # Dynamic URL Derivation
  # Priority: 1) Explicit variable, 2) SSM parameter
  # Pattern: https://{environment_name}.{domain_name}/temporal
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
  
  # Temporal external URL for SSO callbacks and external access
  temporal_external_url = local.resolved_domain_name != "" ? "${local.environment_base_url}/temporal" : ""

  # Keycloak Configuration (optional SSM override)
  # Priority: 1) SSM parameter, 2) explicit variable, 3) derived from domain_name
  keycloak_realm_url = (
    var.use_keycloak_ssm
    ? data.aws_ssm_parameter.keycloak_realm_url[0].value
    : (var.keycloak_realm_url != "" 
       ? var.keycloak_realm_url 
       : (local.resolved_domain_name != "" 
          ? "${local.environment_base_url}/keycloak/realms/riai-sec" 
          : ""))
  )
  
  # SSO Callback URL for Temporal (derived from external URL)
  temporal_sso_callback_url = local.temporal_external_url != "" ? "${local.temporal_external_url}/auth/sso/callback" : ""
  
  # Keycloak Client Secret (from SSM or variable)
  # Priority: 1) Explicit variable, 2) SSM parameter from Keycloak realm automation
  keycloak_client_secret = (
    var.keycloak_client_secret != "" 
    ? var.keycloak_client_secret 
    : (var.use_keycloak_ssm && var.use_keycloak_client_secret_ssm 
       ? try(data.aws_ssm_parameter.keycloak_temporal_client_secret[0].value, "") 
       : "")
  )
}
