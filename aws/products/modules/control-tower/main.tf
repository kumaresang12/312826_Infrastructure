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

  # Control Tower external URL
  control_tower_external_url = var.environment_base_url != "" ? "${var.environment_base_url}${var.control_tower_path}" : ""
  # Control Tower Keycloak role/group names
  control_tower_admin_role    = "${var.keycloak_name_prefix}-control_tower-${var.keycloak_name_env_code}-ct_admin"
  control_tower_admin_group   = "${var.keycloak_name_prefix}-control_tower-${var.keycloak_name_env_code}-ct_admin"
  control_tower_executor_role = "${var.keycloak_name_prefix}-control_tower-${var.keycloak_name_env_code}-ct_executor"
  control_tower_executor_group = "${var.keycloak_name_prefix}-control_tower-${var.keycloak_name_env_code}-ct_executor"

  # New groups: <clientname>-<groupname> (no env suffix)
  # Entra Roles claim value: <clientname>-<groupname>-<environment_name>
  control_tower_admin_new_group          = "control_tower-ct_admin"
  control_tower_admin_new_entra_claim    = "control_tower-ct_admin-${var.environment_name}"
  control_tower_executor_new_group       = "control_tower-ct_executor"
  control_tower_executor_new_entra_claim = "control_tower-ct_executor-${var.environment_name}"

  # Module-specific tags
  module_tags = merge(var.tags, {
    Application = "control_tower"
  })
}

# =============================================================================
# Control Tower Realm Role, Group, and External OIDC Mappers
# =============================================================================
resource "keycloak_role" "control_tower_admin" {
  realm_id    = var.keycloak_realm_name
  name        = local.control_tower_admin_role
  description = "Realm role for Control Tower admins"
}

resource "keycloak_group" "control_tower_admin" {
  realm_id = var.keycloak_realm_name
  name     = local.control_tower_admin_group
}

resource "keycloak_group_roles" "control_tower_admin" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.control_tower_admin.id
  role_ids = [
    keycloak_role.control_tower_admin.id,
    keycloak_role.control_tower_manager.id,
    keycloak_role.control_tower_backend_manager.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_role" "control_tower_executor" {
  realm_id    = var.keycloak_realm_name
  name        = local.control_tower_executor_role
  description = "Realm role for Control Tower executors"
}

resource "keycloak_group" "control_tower_executor" {
  realm_id = var.keycloak_realm_name
  name     = local.control_tower_executor_group
}

resource "keycloak_group_roles" "control_tower_executor" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.control_tower_executor.id
  role_ids = [
    keycloak_role.control_tower_executor.id,
    keycloak_role.control_tower_viewer.id,
    keycloak_role.control_tower_backend_viewer.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_custom_identity_provider_mapper" "control_tower_admin" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.control_tower_admin_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.control_tower_admin_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.control_tower_admin_group
      }
    ])
  }

  depends_on = [
    keycloak_group.control_tower_admin
  ]
}

resource "keycloak_custom_identity_provider_mapper" "control_tower_executor" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.control_tower_executor_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.control_tower_executor_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.control_tower_executor_group
      }
    ])
  }

  depends_on = [
    keycloak_group.control_tower_executor
  ]
}

# =============================================================================
# New Groups for Granular Environment Access
# Format: <clientname>-<groupname>-<environment_name>
# Old groups are preserved. The same-name realm role is NOT assigned to new groups.
# =============================================================================

resource "keycloak_group" "control_tower_admin_new" {
  realm_id = var.keycloak_realm_name
  name     = local.control_tower_admin_new_group
}

resource "keycloak_group_roles" "control_tower_admin_new" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.control_tower_admin_new.id
  role_ids = [
    keycloak_role.control_tower_manager.id,
    keycloak_role.control_tower_backend_manager.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_custom_identity_provider_mapper" "control_tower_admin_new" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.control_tower_admin_new_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.control_tower_admin_new_group}"
    claims = jsonencode([{ key = "roles", value = local.control_tower_admin_new_entra_claim }])
  }

  depends_on = [keycloak_group.control_tower_admin_new]
}

resource "keycloak_group" "control_tower_executor_new" {
  realm_id = var.keycloak_realm_name
  name     = local.control_tower_executor_new_group
}

resource "keycloak_group_roles" "control_tower_executor_new" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.control_tower_executor_new.id
  role_ids = [
    keycloak_role.control_tower_viewer.id,
    keycloak_role.control_tower_backend_viewer.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_custom_identity_provider_mapper" "control_tower_executor_new" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.control_tower_executor_new_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.control_tower_executor_new_group}"
    claims = jsonencode([{ key = "roles", value = local.control_tower_executor_new_entra_claim }])
  }

  depends_on = [keycloak_group.control_tower_executor_new]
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

  # TODO This is just a placeholder, we will need a variable(s) for it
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
  
  # TODO This is just a placeholder, we will need a variable(s) for it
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