# =============================================================================
# Enterprise Memory Submodule - Main Configuration
# =============================================================================
# This submodule creates resources for the Enterprise Memory application.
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

  # Enterprise Memory external URL
  enterprise_memory_external_url = var.environment_base_url != "" ? "${var.environment_base_url}${var.enterprise_memory_path}" : ""

  # Module-specific tags
  module_tags = merge(var.tags, {
    Application = "enterprise-memory"
  })
}

# =============================================================================
# Keycloak OIDC Public Client for Enterprise Memoty
# =============================================================================

resource "keycloak_openid_client" "enterprise_memory" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id

  name        = "Enterprise Memoty Application"
  description = "Public OIDC client for Enterprise Memoty SPA"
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
    "${local.enterprise_memory_external_url}/*",
    "${local.enterprise_memory_external_url}/auth/callback",
    "${local.enterprise_memory_external_url}/silent-renew",
    "${var.environment_base_url}/*"
  ]

  web_origins = [
    "http://localhost:3000",
    local.enterprise_memory_external_url,
    var.environment_base_url
  ]

  valid_post_logout_redirect_uris = [
    "http://localhost:3000/auth/logout",
    "${local.enterprise_memory_external_url}/*",
    "${var.environment_base_url}/*"
  ]

  login_theme = ""
}

# =============================================================================
# Protocol Mappers for Enterprise Memoty Client
# =============================================================================

resource "keycloak_openid_user_realm_role_protocol_mapper" "enterprise_memory_realm_roles" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.enterprise_memory.id
  name      = "realm-roles"

  claim_name          = "roles"
  multivalued         = true
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_group_membership_protocol_mapper" "enterprise_memory_groups" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.enterprise_memory.id
  name      = "groups"

  claim_name          = "groups"
  full_path           = false
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "enterprise_memory_username" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.enterprise_memory.id
  name      = "username"

  user_attribute      = "username"
  claim_name          = "preferred_username"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "enterprise_memory_email" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.enterprise_memory.id
  name      = "email"

  user_attribute      = "email"
  claim_name          = "email"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

# =============================================================================
# Keycloak OIDC Confidential Client for Enterprise Memoty Backend
# =============================================================================

resource "keycloak_openid_client" "enterprise_memory_backend" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id_backend

  name        = "Enterprise Memoty Backend Application"
  description = "Confidential OIDC client for Enterprise Memoty Backend"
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
# Client Roles for Enterprise Memoty
# =============================================================================

resource "keycloak_role" "enterprise_memory_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.enterprise_memory.id
  name        = "manager"
  description = "Manager role for Enterprise Memoty application"
}

resource "keycloak_role" "enterprise_memory_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.enterprise_memory.id
  name        = "viewer"
  description = "Viewer role for Enterprise Memoty application"
}

# =============================================================================
# Client Roles for Enterprise Memoty Backend
# =============================================================================

resource "keycloak_role" "enterprise_memory_backend_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.enterprise_memory_backend.id
  name        = "manager"
  description = "Manager role for Enterprise Memoty Backend application"
}

resource "keycloak_role" "enterprise_memory_backend_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.enterprise_memory_backend.id
  name        = "viewer"
  description = "Viewer role for Enterprise Memoty Backend application"
}

# =============================================================================
# Role Mappers - Add Enterprise Memoty Backend roles to Enterprise Memoty Web client scope
# =============================================================================

resource "keycloak_generic_role_mapper" "enterprise_memory_web_backend_manager" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.enterprise_memory.id
  role_id   = keycloak_role.enterprise_memory_backend_manager.id
}

resource "keycloak_generic_role_mapper" "enterprise_memory_web_backend_viewer" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.enterprise_memory.id
  role_id   = keycloak_role.enterprise_memory_backend_viewer.id
}

# =============================================================================
# Hardcoded Claim Mappers - Region
# =============================================================================

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "enterprise_memory_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.enterprise_memory.id
  name      = "region"

  claim_name       = "region"

  # TODO This is just a pleceholder, we will need a variable(s) for it
  claim_value      = var.aws_region
  
  claim_value_type = "String"

  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = false
}

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "enterprise_memory_backend_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.enterprise_memory_backend.id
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
# SSM Parameters for Enterprise Memoty
# =============================================================================

resource "aws_ssm_parameter" "enterprise_memory_client_id" {
  name        = "${local.ssm_prefix}/enterprise_memory/keycloak/client_id"
  type        = "String"
  value       = keycloak_openid_client.enterprise_memory.client_id
  description = "Keycloak client ID for enterprise_memory (public client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "enterprise_memory_backend_client_id" {
  name        = "${local.ssm_prefix}/enterprise_memory/keycloak/backend_client_id"
  type        = "String"
  value       = keycloak_openid_client.enterprise_memory_backend.client_id
  description = "Keycloak client ID for enterprise_memory backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "enterprise_memory_backend_client_secret" {
  name        = "${local.ssm_prefix}/enterprise_memory/keycloak/backend_client_secret"
  type        = "SecureString"
  value       = keycloak_openid_client.enterprise_memory_backend.client_secret
  description = "Keycloak client secret for enterprise_memory backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "enterprise_memory_keycloak_realm" {
  name        = "${local.ssm_prefix}/enterprise_memory/keycloak/realm"
  type        = "String"
  value       = var.keycloak_realm_name
  description = "Keycloak realm for enterprise_memory"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "enterprise_memory_keycloak_url" {
  name        = "${local.ssm_prefix}/enterprise_memory/keycloak/url"
  type        = "String"
  value       = var.keycloak_external_url
  description = "Keycloak URL for enterprise_memory"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "enterprise_memory_external_url" {
  count = local.enterprise_memory_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/enterprise_memory/external_url"
  type        = "String"
  value       = local.enterprise_memory_external_url
  description = "enterprise_memory external URL"

  tags = local.module_tags
}



