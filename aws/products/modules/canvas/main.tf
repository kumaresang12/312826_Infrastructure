# =============================================================================
# Canvas Submodule - Main Configuration
# =============================================================================
# This submodule creates the Keycloak OIDC client and related configuration
# for the Canvas application.
# =============================================================================

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    keycloak = {
      source  = "keycloak/keycloak"
      version = "~> 5.0"
    }
  }
}

# =============================================================================
# Local Values
# =============================================================================

locals {
  ssm_prefix = "/${var.environment_name}/riai"

  # Canvas external URL
  canvas_external_url = var.environment_base_url != "" ? "${var.environment_base_url}${var.canvas_path}" : ""

  # Module-specific tags
  module_tags = merge(var.tags, {
    Application = "canvas"
  })
}

# =============================================================================
# Keycloak OIDC Public Client for Canvas
# =============================================================================

resource "keycloak_openid_client" "canvas" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id

  name        = "Marketplace Application"
  description = "Public OIDC client for Canvas SPA"
  enabled     = true

  # Public client - no client secret (suitable for SPAs)
  access_type                  = "PUBLIC"
  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  service_accounts_enabled     = false

  # PKCE is required for public clients
  pkce_code_challenge_method = ""

  valid_redirect_uris = [
    "http://localhost:3000/auth/callback",
    "${local.marketplace_external_url}/*",
    "${local.marketplace_external_url}/auth/callback",
    "${local.marketplace_external_url}/silent-renew",
    "${var.environment_base_url}/*"
  ]

  web_origins = [
    "http://localhost:3000",
    local.canvas_external_url,
    var.environment_base_url
  ]

  valid_post_logout_redirect_uris = [
    "http://localhost:3000/auth/logout",
    "${local.marketplace_external_url}/*",
    "${var.environment_base_url}/*"
  ]

  login_theme = ""
}

# =============================================================================
# Protocol Mappers for Marketplace Client
# =============================================================================

resource "keycloak_openid_user_realm_role_protocol_mapper" "marketplace_realm_roles" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.marketplace.id
  name      = "realm-roles"

  claim_name          = "roles"
  multivalued         = true
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_group_membership_protocol_mapper" "marketplace_groups" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.marketplace.id
  name      = "groups"

  claim_name          = "groups"
  full_path           = false
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "marketplace_username" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.marketplace.id
  name      = "username"

  user_attribute      = "username"
  claim_name          = "preferred_username"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "marketplace_email" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.marketplace.id
  name      = "email"

  user_attribute      = "email"
  claim_name          = "email"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

# =============================================================================
# SSM Parameters for Marketplace
# =============================================================================

resource "aws_ssm_parameter" "marketplace_client_id" {
  name        = "${local.ssm_prefix}/marketplace/keycloak/client_id"
  type        = "String"
  value       = keycloak_openid_client.marketplace.client_id
  description = "Keycloak client ID for Marketplace (public client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "marketplace_keycloak_realm" {
  name        = "${local.ssm_prefix}/marketplace/keycloak/realm"
  type        = "String"
  value       = var.keycloak_realm_name
  description = "Keycloak realm for Marketplace"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "marketplace_keycloak_url" {
  name        = "${local.ssm_prefix}/marketplace/keycloak/url"
  type        = "String"
  value       = var.keycloak_external_url
  description = "Keycloak URL for Marketplace"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "marketplace_external_url" {
  count = local.marketplace_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/marketplace/external_url"
  type        = "String"
  value       = local.marketplace_external_url
  description = "Marketplace external URL"

  tags = local.module_tags
}
