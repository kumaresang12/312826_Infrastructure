# =============================================================================
# Tools Submodule - Main Configuration
# =============================================================================

locals {
  # Module-specific tags
  module_tags = merge(var.tags, {
    Application = "tools"
  })

  # SSM Parameter Store prefix
  ssm_prefix = "/${var.environment_name}/riai"

  # Tools role/group naming
  tools_admin_role     = "${var.keycloak_name_prefix}-tools-${var.keycloak_name_env_code}-tools_admin"
  tools_admin_group    = "${var.keycloak_name_prefix}-tools-${var.keycloak_name_env_code}-tools_admin"
  tools_executor_role  = "${var.keycloak_name_prefix}-tools-${var.keycloak_name_env_code}-tools_executor"
  tools_executor_group = "${var.keycloak_name_prefix}-tools-${var.keycloak_name_env_code}-tools_executor"

  # New group names for RIAI-9167 (granular env access, no realm role, no authorized_idp)
  tools_admin_new_group    = "tools-tools_admin"
  tools_executor_new_group = "tools-tools_executor"

  # Authorized IDP role name derived from the OIDC provider alias
  authorized_idp_role_name = "authorized_${var.oidc_identity_provider_alias}"
}

# authorized_idp role lookup (temporary)
data "keycloak_role" "authorized_idp" {
  count    = var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  name     = local.authorized_idp_role_name
}

resource "keycloak_role" "tools_admin" {
  realm_id    = var.keycloak_realm_name
  name        = local.tools_admin_role
  description = "Realm role for Tools admins"
}

resource "keycloak_group" "tools_admin" {
  realm_id = var.keycloak_realm_name
  name     = local.tools_admin_group
}

resource "keycloak_group_roles" "tools_admin" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.tools_admin.id
  role_ids = compact([
    keycloak_role.tools_admin.id,
    keycloak_role.tools_backend_manager.id,
    var.enable_granular_env_access ? data.keycloak_role.authorized_idp[0].id : null,
  ])
}

resource "keycloak_custom_identity_provider_mapper" "tools_admin" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.tools_admin_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.tools_admin_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.tools_admin_group
      }
    ])
  }

  depends_on = [keycloak_group.tools_admin]
}

resource "keycloak_role" "tools_executor" {
  realm_id    = var.keycloak_realm_name
  name        = local.tools_executor_role
  description = "Realm role for Tools executors"
}

resource "keycloak_group" "tools_executor" {
  realm_id = var.keycloak_realm_name
  name     = local.tools_executor_group
}

resource "keycloak_group_roles" "tools_executor" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.tools_executor.id
  role_ids = compact([
    keycloak_role.tools_executor.id,
    keycloak_role.tools_backend_viewer.id,
    var.enable_granular_env_access ? data.keycloak_role.authorized_idp[0].id : null,
  ])
}

resource "keycloak_custom_identity_provider_mapper" "tools_executor" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.tools_executor_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.tools_executor_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.tools_executor_group
      }
    ])
  }

  depends_on = [keycloak_group.tools_executor]
}

# =============================================================================
# New Groups for Granular Environment Access (RIAI-9167)
# Format: <product>-<groupname>
# Old groups are preserved. Realm roles are NOT assigned to new groups.
# =============================================================================

resource "keycloak_group" "tools_admin_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  name     = local.tools_admin_new_group
}

resource "keycloak_group_roles" "tools_admin_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.tools_admin_new[0].id
  role_ids = [
    keycloak_role.tools_backend_manager.id,
  ]
}

resource "keycloak_group" "tools_executor_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  name     = local.tools_executor_new_group
}

resource "keycloak_group_roles" "tools_executor_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.tools_executor_new[0].id
  role_ids = [
    keycloak_role.tools_backend_viewer.id,
  ]
}

# =============================================================================
# Keycloak OIDC Confidential Client for Tools Backend
# =============================================================================

resource "keycloak_openid_client" "tools_backend" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id_backend

  name        = "Tools Backend Application"
  description = "Confidential OIDC client for Tools Backend"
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

resource "keycloak_role" "tools_backend_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.tools_backend.id
  name        = "manager"
  description = "Manager role for Tools Backend application"
}

resource "keycloak_role" "tools_backend_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.tools_backend.id
  name        = "viewer"
  description = "Viewer role for Tools Backend application"
}

# =============================================================================
# SSM Parameters for Tools Backend
# =============================================================================

resource "aws_ssm_parameter" "tools_backend_client_id" {
  name        = "${local.ssm_prefix}/tools/keycloak/backend_client_id"
  type        = "String"
  value       = keycloak_openid_client.tools_backend.client_id
  description = "Keycloak client ID for tools backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "tools_backend_client_secret" {
  name        = "${local.ssm_prefix}/tools/keycloak/backend_client_secret"
  type        = "SecureString"
  value       = keycloak_openid_client.tools_backend.client_secret
  description = "Keycloak client secret for tools backend (confidential client)"

  tags = local.module_tags
}
