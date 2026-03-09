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
# ALB Configuration (from EKS pipeline) - Optional for Keycloak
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
# OIDC Identity Provider Configuration (from SSM)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "keycloak_oidc_display_name" {
  name  = "${local.ssm_prefix}/keycloak/idp/display_name"
}

data "aws_ssm_parameter" "keycloak_oidc_enabled" {
  name  = "${local.ssm_prefix}/keycloak/idp/enabled"
}

data "aws_ssm_parameter" "keycloak_oidc_authorization_url" {
  name  = "${local.ssm_prefix}/keycloak/idp/authorization_url"
}

data "aws_ssm_parameter" "keycloak_oidc_token_url" {
  name  = "${local.ssm_prefix}/keycloak/idp/token_url"
}

data "aws_ssm_parameter" "keycloak_oidc_user_info_url" {
  name  = "${local.ssm_prefix}/keycloak/idp/user_info_url"
}

data "aws_ssm_parameter" "keycloak_oidc_jwks_url" {
  name  = "${local.ssm_prefix}/keycloak/idp/jwks_url"
}

data "aws_ssm_parameter" "keycloak_oidc_issuer" {
  name  = "${local.ssm_prefix}/keycloak/idp/issuer"
}

data "aws_ssm_parameter" "keycloak_oidc_logout_url" {
  name  = "${local.ssm_prefix}/keycloak/idp/logout_url"
}

data "aws_ssm_parameter" "keycloak_oidc_client_id" {
  name  = "${local.ssm_prefix}/keycloak/idp/client_id"
}

data "aws_ssm_parameter" "keycloak_oidc_client_secret" {
  name            = "${local.ssm_prefix}/keycloak/idp/client_secret"
  with_decryption = true
}

data "aws_ssm_parameter" "keycloak_oidc_default_scopes" {
  name  = "${local.ssm_prefix}/keycloak/idp/default_scopes"
}

data "aws_ssm_parameter" "keycloak_oidc_sync_mode" {
  name  = "${local.ssm_prefix}/keycloak/idp/sync_mode"
}

data "aws_ssm_parameter" "keycloak_oidc_hide_on_login_page" {
  name  = "${local.ssm_prefix}/keycloak/idp/hide_on_login_page"
}

data "aws_ssm_parameter" "keycloak_oidc_client_auth_method" {
  name  = "${local.ssm_prefix}/keycloak/idp/client_auth_method"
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
  aurora_endpoint = var.use_aurora_ssm ? data.aws_ssm_parameter.aurora_endpoint.value : var.aurora_endpoint
  
  # =============================================================================
  # Dynamic URL Derivation
  # Priority: 1) Explicit variable, 2) SSM parameter
  # Pattern: https://{environment_name}.{domain_name}/keycloak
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
  
  # Keycloak external URL for SSO callbacks and external access
  keycloak_external_url = local.resolved_domain_name != "" ? "${local.environment_base_url}/keycloak" : ""
  
  # Keycloak realm URL for OIDC configuration
  keycloak_realm_url = local.resolved_domain_name != "" ? "${local.keycloak_external_url}/realms/${var.client_alias}" : ""

  # OIDC IdP configuration resolved from SSM
  resolved_oidc_identity_provider_display_name = data.aws_ssm_parameter.keycloak_oidc_display_name.value
  resolved_oidc_identity_provider_enabled = lower(data.aws_ssm_parameter.keycloak_oidc_enabled.value) == "true"
  resolved_oidc_identity_provider_authorization_url = data.aws_ssm_parameter.keycloak_oidc_authorization_url.value
  resolved_oidc_identity_provider_token_url = data.aws_ssm_parameter.keycloak_oidc_token_url.value
  resolved_oidc_identity_provider_user_info_url = data.aws_ssm_parameter.keycloak_oidc_user_info_url.value
  resolved_oidc_identity_provider_jwks_url = data.aws_ssm_parameter.keycloak_oidc_jwks_url.value
  resolved_oidc_identity_provider_issuer = data.aws_ssm_parameter.keycloak_oidc_issuer.value
  resolved_oidc_identity_provider_logout_url = data.aws_ssm_parameter.keycloak_oidc_logout_url.value
  resolved_oidc_identity_provider_client_id = data.aws_ssm_parameter.keycloak_oidc_client_id.value
  resolved_oidc_identity_provider_client_secret = data.aws_ssm_parameter.keycloak_oidc_client_secret.value
  resolved_oidc_identity_provider_default_scopes = data.aws_ssm_parameter.keycloak_oidc_default_scopes.value
  resolved_oidc_identity_provider_sync_mode = data.aws_ssm_parameter.keycloak_oidc_sync_mode.value
  resolved_oidc_identity_provider_hide_on_login_page = lower(data.aws_ssm_parameter.keycloak_oidc_hide_on_login_page.value) == "true"
  resolved_oidc_identity_provider_client_auth_method = data.aws_ssm_parameter.keycloak_oidc_client_auth_method.value
}
