# =============================================================================
# UMP Submodule - Main Configuration
# =============================================================================
# This submodule creates resources for the Unified Marketing Platform (UMP).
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
# Data Sources
# =============================================================================
# Canvas role IDs are passed in directly from the Canvas module outputs
# via var.canvas_web_manager_role_id / canvas_web_viewer_role_id /
# canvas_backend_manager_role_id / canvas_backend_viewer_role_id.

# authorized_accenture_eso role lookup (temporary)
data "keycloak_role" "authorized_accenture_eso" {
  realm_id = var.keycloak_realm_name
  name     = local.authorized_idp_role_name
}

# =============================================================================
# Local Values
# =============================================================================

locals {
  ssm_prefix = "/${var.environment_name}/riai"

  # IDP access gate role name — derived from the IDP alias
  authorized_idp_role_name = "authorized_${var.oidc_identity_provider_alias}"

  # UMP external URL
  ump_external_url = var.environment_base_url != "" ? "${var.environment_base_url}${var.ump_path}" : ""
  # UMP Keycloak role/group names
  ump_admin_role    = "${var.keycloak_name_prefix}-ump-${var.keycloak_name_env_code}-ump_admin"
  ump_admin_group   = "${var.keycloak_name_prefix}-ump-${var.keycloak_name_env_code}-platform_admin"
  ump_executor_role = "${var.keycloak_name_prefix}-ump-${var.keycloak_name_env_code}-ump_executor"
  ump_executor_group = "${var.keycloak_name_prefix}-ump-${var.keycloak_name_env_code}-marketeer"

  # New groups: <clientname>-<groupname> (no env suffix)
  # Entra Roles claim value: <clientname>-<groupname>-<environment_name>
  ump_admin_new_group          = "ump-platform_admin"
  ump_admin_new_entra_claim    = "ump-platform_admin-${var.environment_name}"
  ump_executor_new_group       = "ump-marketeer"
  ump_executor_new_entra_claim = "ump-marketeer-${var.environment_name}"

  # Module-specific tags
  module_tags = merge(var.tags, {
    Application = "ump"
  })
}

# =============================================================================
# UMP Realm Role, Group, and External OIDC Mappers
# =============================================================================
resource "keycloak_role" "ump_admin" {
  realm_id    = var.keycloak_realm_name
  name        = local.ump_admin_role
  description = "Realm role for UMP admins"
}

resource "keycloak_group" "ump_admin" {
  realm_id = var.keycloak_realm_name
  name     = local.ump_admin_group
}

resource "keycloak_group_roles" "ump_admin" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.ump_admin.id
  role_ids = compact([
    keycloak_role.ump_admin.id,
    keycloak_role.ump_manager.id,
    keycloak_role.ump_backend_manager.id,
    var.canvas_web_manager_role_id,
    var.canvas_backend_manager_role_id,
    data.keycloak_role.authorized_accenture_eso.id,
  ])
}

resource "keycloak_role" "ump_executor" {
  realm_id    = var.keycloak_realm_name
  name        = local.ump_executor_role
  description = "Realm role for UMP executors"
}

resource "keycloak_group" "ump_executor" {
  realm_id = var.keycloak_realm_name
  name     = local.ump_executor_group
}

resource "keycloak_group_roles" "ump_executor" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.ump_executor.id
  role_ids = compact([
    keycloak_role.ump_executor.id,
    keycloak_role.ump_viewer.id,
    keycloak_role.ump_backend_viewer.id,
    var.canvas_web_viewer_role_id,
    var.canvas_backend_viewer_role_id,
    data.keycloak_role.authorized_accenture_eso.id,
  ])
}

resource "keycloak_custom_identity_provider_mapper" "ump_admin" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.ump_admin_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.ump_admin_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.ump_admin_group
      }
    ])
  }

  depends_on = [
    keycloak_group.ump_admin
  ]
}

resource "keycloak_custom_identity_provider_mapper" "ump_executor" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.ump_executor_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.ump_executor_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.ump_executor_group
      }
    ])
  }

  depends_on = [
    keycloak_group.ump_executor
  ]
}

# =============================================================================
# New Groups for Granular Environment Access
# Format: <clientname>-<groupname>-<environment_name>
# Old groups are preserved. The same-name realm role is NOT assigned to new groups.
# =============================================================================

resource "keycloak_group" "ump_admin_new" {
  realm_id = var.keycloak_realm_name
  name     = local.ump_admin_new_group
}

resource "keycloak_group_roles" "ump_admin_new" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.ump_admin_new.id
  role_ids = compact([
    keycloak_role.ump_manager.id,
    keycloak_role.ump_backend_manager.id,
    var.canvas_web_manager_role_id,
    var.canvas_backend_manager_role_id,
    data.keycloak_role.authorized_accenture_eso.id,
  ])
}

resource "keycloak_custom_identity_provider_mapper" "ump_admin_new" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.ump_admin_new_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.ump_admin_new_group}"
    claims = jsonencode([{ key = "roles", value = local.ump_admin_new_entra_claim }])
  }

  depends_on = [keycloak_group.ump_admin_new]
}

resource "keycloak_group" "ump_executor_new" {
  realm_id = var.keycloak_realm_name
  name     = local.ump_executor_new_group
}

resource "keycloak_group_roles" "ump_executor_new" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.ump_executor_new.id
  role_ids = compact([
    keycloak_role.ump_viewer.id,
    keycloak_role.ump_backend_viewer.id,
    var.canvas_web_viewer_role_id,
    var.canvas_backend_viewer_role_id,
    data.keycloak_role.authorized_accenture_eso.id,
  ])
}

resource "keycloak_custom_identity_provider_mapper" "ump_executor_new" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.ump_executor_new_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.ump_executor_new_group}"
    claims = jsonencode([{ key = "roles", value = local.ump_executor_new_entra_claim }])
  }

  depends_on = [keycloak_group.ump_executor_new]
}

# =============================================================================
# Keycloak OIDC Public Client for UMP
# =============================================================================

resource "keycloak_openid_client" "ump" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id

  name        = "UMP Application"
  description = "Public OIDC client for UMP SPA"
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
    "${local.ump_external_url}/*",
    "${local.ump_external_url}/auth/callback",
    "${local.ump_external_url}/silent-renew",
    "${var.environment_base_url}/*"
  ]

  web_origins = [
    "http://localhost:3000",
    local.ump_external_url,
    var.environment_base_url
  ]

  valid_post_logout_redirect_uris = [
    "http://localhost:3000/auth/logout",
    "${local.ump_external_url}/*",
    "${var.environment_base_url}/*"
  ]

  login_theme = ""
}

# =============================================================================
# Protocol Mappers for UMP Client
# =============================================================================

resource "keycloak_openid_user_realm_role_protocol_mapper" "ump_realm_roles" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.ump.id
  name      = "realm-roles"

  claim_name          = "roles"
  multivalued         = true
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_group_membership_protocol_mapper" "ump_groups" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.ump.id
  name      = "groups"

  claim_name          = "groups"
  full_path           = false
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "ump_username" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.ump.id
  name      = "username"

  user_attribute      = "username"
  claim_name          = "preferred_username"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "ump_email" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.ump.id
  name      = "email"

  user_attribute      = "email"
  claim_name          = "email"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

# =============================================================================
# Keycloak OIDC Confidential Client for UMP Backend
# =============================================================================

resource "keycloak_openid_client" "ump_backend" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id_backend

  name        = "UMP Backend Application"
  description = "Confidential OIDC client for UMP Backend"
  enabled     = true

  # Confidential client - has client secret
  access_type                  = "CONFIDENTIAL"
  standard_flow_enabled        = false
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  service_accounts_enabled     = true

  # Disable full scope, roles are assigned via keycloak_generic_role_mapper
  full_scope_allowed = false

  # Enable Standard Token Exchange
  standard_token_exchange_enabled = true

  valid_redirect_uris = []
  web_origins         = []
}

# =============================================================================
# Client Roles for UMP
# =============================================================================

resource "keycloak_role" "ump_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.ump.id
  name        = "manager"
  description = "Manager role for UMP application"
}

resource "keycloak_role" "ump_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.ump.id
  name        = "viewer"
  description = "Viewer role for UMP application"
}

# =============================================================================
# Client Roles for UMP Backend
# =============================================================================

resource "keycloak_role" "ump_backend_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.ump_backend.id
  name        = "manager"
  description = "Manager role for UMP Backend application"
}

resource "keycloak_role" "ump_backend_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.ump_backend.id
  name        = "viewer"
  description = "Viewer role for UMP Backend application"
}

# =============================================================================
# Role Mappers - Add UMP Backend roles to UMP Web client scope
# =============================================================================

resource "keycloak_generic_role_mapper" "ump_web_backend_manager" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.ump.id
  role_id   = keycloak_role.ump_backend_manager.id
}

resource "keycloak_generic_role_mapper" "ump_web_backend_viewer" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.ump.id
  role_id   = keycloak_role.ump_backend_viewer.id
}

# =============================================================================
# Hardcoded Claim Mappers - Region
# =============================================================================

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "ump_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.ump.id
  name      = "region"

  claim_name       = "region"

  # TODO This is just a placeholder, we will need a variable(s) for it
  claim_value      = var.aws_region
  
  claim_value_type = "String"

  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = false
}

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "ump_backend_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.ump_backend.id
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
# SSM Parameters for UMP
# =============================================================================

resource "aws_ssm_parameter" "ump_client_id" {
  name        = "${local.ssm_prefix}/ump/keycloak/client_id"
  type        = "String"
  value       = keycloak_openid_client.ump.client_id
  description = "Keycloak client ID for ump (public client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "ump_backend_client_id" {
  name        = "${local.ssm_prefix}/ump/keycloak/backend_client_id"
  type        = "String"
  value       = keycloak_openid_client.ump_backend.client_id
  description = "Keycloak client ID for ump backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "ump_backend_client_secret" {
  name        = "${local.ssm_prefix}/ump/keycloak/backend_client_secret"
  type        = "SecureString"
  value       = keycloak_openid_client.ump_backend.client_secret
  description = "Keycloak client secret for ump backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "ump_keycloak_realm" {
  name        = "${local.ssm_prefix}/ump/keycloak/realm"
  type        = "String"
  value       = var.keycloak_realm_name
  description = "Keycloak realm for ump"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "ump_keycloak_url" {
  name        = "${local.ssm_prefix}/ump/keycloak/url"
  type        = "String"
  value       = var.keycloak_external_url
  description = "Keycloak URL for ump"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "ump_external_url" {
  count = local.ump_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/ump/external_url"
  type        = "String"
  value       = local.ump_external_url
  description = "ump external URL"

  tags = local.module_tags
}
