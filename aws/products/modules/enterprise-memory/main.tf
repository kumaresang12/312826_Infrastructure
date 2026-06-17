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
      version = "~> 5.0"
    }
  }
}

# =============================================================================
# Local Values
# =============================================================================

# authorized_accenture_eso role lookup (temporary)
data "keycloak_role" "authorized_accenture_eso" {
  realm_id = var.keycloak_realm_name
  name     = local.authorized_idp_role_name
}

locals {
  ssm_prefix = "/${var.environment_name}/riai"

  # IDP access gate role name — derived from the IDP alias
  authorized_idp_role_name = "authorized_${var.oidc_identity_provider_alias}"

  # Enterprise Memory external URL
  enterprise_memory_external_url = var.environment_base_url != "" ? "${var.environment_base_url}${var.enterprise_memory_path}" : ""
  # Enterprise Memory Keycloak role/group names
  enterprise_memory_admin_role     = "${var.keycloak_name_prefix}-enterprise_memory-${var.keycloak_name_env_code}-em_admin"
  enterprise_memory_admin_group    = "${var.keycloak_name_prefix}-enterprise_memory-${var.keycloak_name_env_code}-em_admin"
  enterprise_memory_executor_role  = "${var.keycloak_name_prefix}-enterprise_memory-${var.keycloak_name_env_code}-em_executor"
  enterprise_memory_executor_group = "${var.keycloak_name_prefix}-enterprise_memory-${var.keycloak_name_env_code}-em_executor"

  # New groups: <clientname>-<groupname> (no env suffix)
  # Entra Roles claim value: <clientname>-<groupname>-<environment_name>
  enterprise_memory_admin_new_group          = "enterprise_memory-em_admin"
  enterprise_memory_admin_new_entra_claim    = "enterprise_memory-em_admin-${var.environment_name}"
  enterprise_memory_executor_new_group       = "enterprise_memory-em_executor"
  enterprise_memory_executor_new_entra_claim = "enterprise_memory-em_executor-${var.environment_name}"

  # Module-specific tags
  module_tags = merge(var.tags, {
    Application = "enterprise-memory"
  })
}

resource "keycloak_role" "enterprise_memory_admin" {
  realm_id    = var.keycloak_realm_name
  name        = local.enterprise_memory_admin_role
  description = "Realm role for Enterprise Memory admins"
}

resource "keycloak_group" "enterprise_memory_admin" {
  realm_id = var.keycloak_realm_name
  name     = local.enterprise_memory_admin_group
}

resource "keycloak_group_roles" "enterprise_memory_admin" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.enterprise_memory_admin.id
  role_ids = [
    keycloak_role.enterprise_memory_admin.id,
    keycloak_role.enterprise_memory_manager.id,
    keycloak_role.enterprise_memory_backend_manager.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_role" "enterprise_memory_executor" {
  realm_id    = var.keycloak_realm_name
  name        = local.enterprise_memory_executor_role
  description = "Realm role for Enterprise Memory executors"
}

resource "keycloak_group" "enterprise_memory_executor" {
  realm_id = var.keycloak_realm_name
  name     = local.enterprise_memory_executor_group
}

resource "keycloak_group_roles" "enterprise_memory_executor" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.enterprise_memory_executor.id
  role_ids = [
    keycloak_role.enterprise_memory_executor.id,
    keycloak_role.enterprise_memory_viewer.id,
    keycloak_role.enterprise_memory_backend_viewer.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_custom_identity_provider_mapper" "enterprise_memory_admin" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.enterprise_memory_admin_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.enterprise_memory_admin_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.enterprise_memory_admin_group
      }
    ])
  }

  depends_on = [
    keycloak_group.enterprise_memory_admin
  ]
}

resource "keycloak_custom_identity_provider_mapper" "enterprise_memory_executor" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.enterprise_memory_executor_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.enterprise_memory_executor_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.enterprise_memory_executor_group
      }
    ])
  }

  depends_on = [
    keycloak_group.enterprise_memory_executor
  ]
}

# =============================================================================
# New Groups for Granular Environment Access
# Format: <clientname>-<groupname>-<environment_name>
# Old groups are preserved. The same-name realm role is NOT assigned to new groups.
# =============================================================================

resource "keycloak_group" "enterprise_memory_admin_new" {
  realm_id = var.keycloak_realm_name
  name     = local.enterprise_memory_admin_new_group
}

resource "keycloak_group_roles" "enterprise_memory_admin_new" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.enterprise_memory_admin_new.id
  role_ids = [
    keycloak_role.enterprise_memory_manager.id,
    keycloak_role.enterprise_memory_backend_manager.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_custom_identity_provider_mapper" "enterprise_memory_admin_new" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.enterprise_memory_admin_new_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.enterprise_memory_admin_new_group}"
    claims = jsonencode([{ key = "roles", value = local.enterprise_memory_admin_new_entra_claim }])
  }

  depends_on = [keycloak_group.enterprise_memory_admin_new]
}

resource "keycloak_group" "enterprise_memory_executor_new" {
  realm_id = var.keycloak_realm_name
  name     = local.enterprise_memory_executor_new_group
}

resource "keycloak_group_roles" "enterprise_memory_executor_new" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.enterprise_memory_executor_new.id
  role_ids = [
    keycloak_role.enterprise_memory_viewer.id,
    keycloak_role.enterprise_memory_backend_viewer.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_custom_identity_provider_mapper" "enterprise_memory_executor_new" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.enterprise_memory_executor_new_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.enterprise_memory_executor_new_group}"
    claims = jsonencode([{ key = "roles", value = local.enterprise_memory_executor_new_entra_claim }])
  }

  depends_on = [keycloak_group.enterprise_memory_executor_new]
}

# =============================================================================
# Keycloak OIDC Public Client for Enterprise Memory
# =============================================================================

resource "keycloak_openid_client" "enterprise_memory" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id

  name        = "Enterprise Memory Application"
  description = "Public OIDC client for Enterprise Memory SPA"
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
# Protocol Mappers for Enterprise Memory Client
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
# Keycloak OIDC Confidential Client for Enterprise Memory Backend
# =============================================================================

resource "keycloak_openid_client" "enterprise_memory_backend" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id_backend

  name        = "Enterprise Memory Backend Application"
  description = "Confidential OIDC client for Enterprise Memory Backend"
  enabled     = true

  # Confidential client - has client secret
  access_type                  = "CONFIDENTIAL"
  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  service_accounts_enabled     = true

  # Enable Standard Token Exchange
  standard_token_exchange_enabled = true

  valid_redirect_uris = [
    "http://localhost:3000/auth/callback"
  ]
  web_origins         = []
}

# =============================================================================
# Client Roles for Enterprise Memory
# =============================================================================

resource "keycloak_role" "enterprise_memory_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.enterprise_memory.id
  name        = "manager"
  description = "Manager role for Enterprise Memory application"
}

resource "keycloak_role" "enterprise_memory_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.enterprise_memory.id
  name        = "viewer"
  description = "Viewer role for Enterprise Memory application"
}

# =============================================================================
# Client Roles for Enterprise Memory Backend
# =============================================================================

resource "keycloak_role" "enterprise_memory_backend_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.enterprise_memory_backend.id
  name        = "manager"
  description = "Manager role for Enterprise Memory Backend application"
}

resource "keycloak_role" "enterprise_memory_backend_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.enterprise_memory_backend.id
  name        = "viewer"
  description = "Viewer role for Enterprise Memory Backend application"
}

# =============================================================================
# Role Mappers - Add Enterprise Memory Backend roles to Enterprise Memory Web client scope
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

  # TODO This is just a placeholder, we will need a variable(s) for it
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
  
  # TODO This is just a placeholder, we will need a variable(s) for it
  claim_value      = var.aws_region
  
  claim_value_type = "String"

  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = false
}

# =============================================================================
# SSM Parameters for Enterprise Memory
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
