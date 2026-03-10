# =============================================================================
# Control Tower Submodule - Main Configuration
# =============================================================================
# This submodule creates resources for the Control Tower application.
# Currently a placeholder - resources will be added as needed.
# =============================================================================

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    keycloak = {
      source  = "keycloak/keycloak"
      version = "~> 5.6.0"
    }
  }
}

# =============================================================================
# Local Values
# =============================================================================

locals {
  ssm_prefix = "/${var.environment_name}/riai"

  # Control Tower external URL
  control_tower_external_url = var.environment_base_url != "" ? "${var.environment_base_url}${var.control_tower_path}" : ""

  # Module-specific tags
  module_tags = merge(var.tags, {
    Application = "control_tower"
  })
}

# =============================================================================
# Keycloak OIDC Public Client for Control Tower
# =============================================================================

resource "keycloak_openid_client" "control_tower" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id

  name        = "Control Tower Application"
  description = "Public OIDC client for Control Tower SPA"
  enabled     = true

  # Public client - no client secret (suitable for SPAs)
  access_type                  = "PUBLIC"
  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  service_accounts_enabled     = false

  # Disable full scope, roles are assigned via keycloak_generic_role_mapper
  full_scope_allowed = false

  # PKCE is required for public clients
  pkce_code_challenge_method = ""

  valid_redirect_uris = [
    "http://localhost:3000/auth/callback",
    "${local.control_tower_external_url}/*",
    "${local.control_tower_external_url}/auth/callback",
    "${local.control_tower_external_url}/silent-renew",
    "${var.environment_base_url}/*"
  ]

  web_origins = [
    "http://localhost:3000",
    local.control_tower_external_url,
    var.environment_base_url
  ]

  valid_post_logout_redirect_uris = [
    "http://localhost:3000/auth/logout",
    "${local.control_tower_external_url}/*",
    "${var.environment_base_url}/*"
  ]

  login_theme = ""
}

# =============================================================================
# Protocol Mappers for Control Tower Client
# =============================================================================

resource "keycloak_openid_user_realm_role_protocol_mapper" "control_tower_realm_roles" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_tower.id
  name      = "realm-roles"

  claim_name          = "roles"
  multivalued         = true
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_group_membership_protocol_mapper" "control_tower_groups" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_tower.id
  name      = "groups"

  claim_name          = "groups"
  full_path           = false
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "control_tower_username" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_tower.id
  name      = "username"

  user_attribute      = "username"
  claim_name          = "preferred_username"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "control_tower_email" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_tower.id
  name      = "email"

  user_attribute      = "email"
  claim_name          = "email"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

# =============================================================================
# Keycloak OIDC Confidential Client for Control Tower Backend
# =============================================================================

resource "keycloak_openid_client" "control_tower_backend" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id_backend

  name        = "Control Tower Backend Application"
  description = "Confidential OIDC client for Control Tower Backend"
  enabled     = true

  # Confidential client - has client secret
  access_type                  = "CONFIDENTIAL"
  standard_flow_enabled        = false
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  service_accounts_enabled     = true

  # Enable Standard Token Exchange
  standard_token_exchange_enabled = true

  valid_redirect_uris = []
  web_origins         = []
}

# =============================================================================
# Client Roles for Control Tower
# =============================================================================

resource "keycloak_role" "control_tower_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.control_tower.id
  name        = "manager"
  description = "Manager role for Control Tower application"
}

resource "keycloak_role" "control_tower_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.control_tower.id
  name        = "viewer"
  description = "Viewer role for Control Tower application"
}

# =============================================================================
# Client Roles for Control Tower Backend
# =============================================================================

resource "keycloak_role" "control_tower_backend_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.control_tower_backend.id
  name        = "manager"
  description = "Manager role for Control Tower Backend application"
}

resource "keycloak_role" "control_tower_backend_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.control_tower_backend.id
  name        = "viewer"
  description = "Viewer role for Control Tower Backend application"
}

# =============================================================================
# Role Mappers - Add Control Tower Backend roles to Control Tower Web client scope
# =============================================================================

resource "keycloak_generic_role_mapper" "control_tower_web_backend_manager" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_tower.id
  role_id   = keycloak_role.control_tower_backend_manager.id
}

resource "keycloak_generic_role_mapper" "control_tower_web_backend_viewer" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_tower.id
  role_id   = keycloak_role.control_tower_backend_viewer.id
}

# =============================================================================
# Hardcoded Claim Mappers - Region
# =============================================================================

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "control_tower_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_tower.id
  name      = "region"

  claim_name       = "region"

  # TODO This is just a pleceholder, we will need a variable(s) for it
  claim_value      = var.aws_region
  
  claim_value_type = "String"

  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = false
}

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "control_tower_backend_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_tower_backend.id
  name      = "region"

  claim_name       = "region"
  
  # TODO This is just a pleceholder, we will need a variable(s) for it
  claim_value      = var.aws_region
  
  claim_value_type = "String"

  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = false
}

# =============================================================================
# SSM Parameters for Control Tower
# =============================================================================

resource "aws_ssm_parameter" "control_tower_client_id" {
  name        = "${local.ssm_prefix}/control_tower/keycloak/client_id"
  type        = "String"
  value       = keycloak_openid_client.control_tower.client_id
  description = "Keycloak client ID for control_tower (public client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "control_tower_backend_client_id" {
  name        = "${local.ssm_prefix}/control_tower/keycloak/backend_client_id"
  type        = "String"
  value       = keycloak_openid_client.control_tower_backend.client_id
  description = "Keycloak client ID for control_tower backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "control_tower_backend_client_secret" {
  name        = "${local.ssm_prefix}/control_tower/keycloak/backend_client_secret"
  type        = "SecureString"
  value       = keycloak_openid_client.control_tower_backend.client_secret
  description = "Keycloak client secret for control_tower backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "control_tower_keycloak_realm" {
  name        = "${local.ssm_prefix}/control_tower/keycloak/realm"
  type        = "String"
  value       = var.keycloak_realm_name
  description = "Keycloak realm for control_tower"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "control_tower_keycloak_url" {
  name        = "${local.ssm_prefix}/control_tower/keycloak/url"
  type        = "String"
  value       = var.keycloak_external_url
  description = "Keycloak URL for control_tower"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "control_tower_external_url" {
  count = local.control_tower_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/control_tower/external_url"
  type        = "String"
  value       = local.control_tower_external_url
  description = "control_tower external URL"

  tags = local.module_tags
}
