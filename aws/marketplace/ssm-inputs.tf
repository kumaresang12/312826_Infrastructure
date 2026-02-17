# =============================================================================
# SSM Parameter Store - Read Dependencies from Previous Pipelines
# =============================================================================
# This file reads configuration values that were written by upstream pipelines
# (Keycloak, Foundation) to enable loose coupling between deployment stages.
# =============================================================================

# -----------------------------------------------------------------------------
# Keycloak Configuration (from Keycloak pipeline)
# -----------------------------------------------------------------------------
# These parameters are required for the keycloak/keycloak provider to create
# the Marketplace OIDC client. The Keycloak pipeline stores these values in SSM.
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
# Local values derived from SSM parameters
# -----------------------------------------------------------------------------
locals {
  # Keycloak configuration
  keycloak_external_url   = data.aws_ssm_parameter.keycloak_external_url.value
  keycloak_admin_user     = data.aws_ssm_parameter.keycloak_admin_user.value
  keycloak_admin_password = data.aws_ssm_parameter.keycloak_admin_password.value
  keycloak_realm_name     = data.aws_ssm_parameter.keycloak_realm_name.value

  # Domain configuration - prefer variable, fall back to SSM
  resolved_domain_name = var.domain_name != "" ? var.domain_name : (
    var.use_ssm_domain ? data.aws_ssm_parameter.domain_name[0].value : ""
  )

  # Environment base URL
  environment_base_url = var.use_ssm_domain && var.domain_name == "" ? (
    data.aws_ssm_parameter.environment_base_url[0].value
  ) : "https://${var.environment_name}.${local.resolved_domain_name}"

  # Marketplace URL
  marketplace_external_url = "${local.environment_base_url}${var.marketplace_path}"
}
