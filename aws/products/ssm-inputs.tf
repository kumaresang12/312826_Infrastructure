# =============================================================================
# SSM Parameter Store - Read Dependencies from Previous Pipelines
# =============================================================================
# This file reads configuration values from upstream pipelines
# (Foundation, Keycloak) to enable loose coupling between deployment stages.
# =============================================================================

# Note: ssm_prefix is defined in locals.tf

# -----------------------------------------------------------------------------
# Keycloak Configuration (from Keycloak pipeline)
# Required for creating OIDC clients in products
# -----------------------------------------------------------------------------

data "aws_ssm_parameter" "keycloak_external_url" {
  name = "${local.ssm_prefix}/keycloak/external_url"
}

data "aws_ssm_parameter" "keycloak_admin_user" {
  name            = "${local.ssm_prefix}/keycloak/admin_user"
  with_decryption = true
}

data "aws_ssm_parameter" "keycloak_admin_password" {
  name            = "${local.ssm_prefix}/keycloak/admin_password"
  with_decryption = true
}

data "aws_ssm_parameter" "keycloak_realm_name" {
  name = "${local.ssm_prefix}/keycloak/realm_name"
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
  # Keycloak Configuration
  keycloak_external_url   = data.aws_ssm_parameter.keycloak_external_url.value
  keycloak_admin_user     = data.aws_ssm_parameter.keycloak_admin_user.value
  keycloak_admin_password = data.aws_ssm_parameter.keycloak_admin_password.value
  keycloak_realm_name     = data.aws_ssm_parameter.keycloak_realm_name.value
}
