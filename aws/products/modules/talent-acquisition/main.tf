# =============================================================================
# Talent Acquisition Submodule - Main Configuration
# =============================================================================
# This submodule creates resources for the Talent Acquisition platform.
# =============================================================================

# =============================================================================
# Local Values
# =============================================================================

locals {
  ssm_prefix = "/${var.environment_name}/riai"

  # Talent Acquisition external URL
  talent_acquisition_external_url = var.environment_base_url != "" ? "${var.environment_base_url}${var.talent_acquisition_path}" : ""
  # Talent Acquisition Keycloak role/group names
  talent_acquisition_admin_role    = "${var.keycloak_name_prefix}-talent-acquisition-${var.keycloak_name_env_code}-talent_acquisition_admin"
  talent_acquisition_admin_group   = "${var.keycloak_name_prefix}-talent-acquisition-${var.keycloak_name_env_code}-platform_admin"
  talent_acquisition_executor_role = "${var.keycloak_name_prefix}-talent-acquisition-${var.keycloak_name_env_code}-talent_acquisition_executor"
  talent_acquisition_executor_group = "${var.keycloak_name_prefix}-talent-acquisition-${var.keycloak_name_env_code}-recruiter"

  # authorized_idp role name for granular env access
  authorized_idp_role_name = "authorized_${var.oidc_identity_provider_alias}"

  # New restricted group names
  talent_acquisition_admin_new_group    = "talent-acquisition-platform_admin"
  talent_acquisition_executor_new_group = "talent-acquisition-recruiter"

  # Module-specific tags
  module_tags = merge(var.tags, {
    Application = "talent-acquisition"
  })
}

# =============================================================================
# Authorized IDP Realm Role (for granular env access)
# =============================================================================
data "keycloak_role" "authorized_idp" {
  count    = var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  name     = local.authorized_idp_role_name
}

# =============================================================================
# Talent Acquisition Realm Role, Group, and External OIDC Mappers
# =============================================================================
resource "keycloak_role" "talent_acquisition_admin" {
  realm_id    = var.keycloak_realm_name
  name        = local.talent_acquisition_admin_role
  description = "Realm role for Talent Acquisition admins"
}

resource "keycloak_group" "talent_acquisition_admin" {
  realm_id = var.keycloak_realm_name
  name     = local.talent_acquisition_admin_group
}

resource "keycloak_group_roles" "talent_acquisition_admin" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.talent_acquisition_admin.id
  role_ids = compact([
    keycloak_role.talent_acquisition_admin.id,
    keycloak_role.talent_acquisition_manager.id,
    keycloak_role.talent_acquisition_backend_manager.id,
    var.enable_granular_env_access ? data.keycloak_role.authorized_idp[0].id : null,
  ])
}

resource "keycloak_role" "talent_acquisition_executor" {
  realm_id    = var.keycloak_realm_name
  name        = local.talent_acquisition_executor_role
  description = "Realm role for Talent Acquisition executors"
}

resource "keycloak_group" "talent_acquisition_executor" {
  realm_id = var.keycloak_realm_name
  name     = local.talent_acquisition_executor_group
}

resource "keycloak_group_roles" "talent_acquisition_executor" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.talent_acquisition_executor.id
  role_ids = compact([
    keycloak_role.talent_acquisition_executor.id,
    keycloak_role.talent_acquisition_viewer.id,
    keycloak_role.talent_acquisition_backend_viewer.id,
    var.enable_granular_env_access ? data.keycloak_role.authorized_idp[0].id : null,
  ])
}

resource "keycloak_custom_identity_provider_mapper" "talent_acquisition_admin" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.talent_acquisition_admin_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.talent_acquisition_admin_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.talent_acquisition_admin_group
      }
    ])
  }

  depends_on = [
    keycloak_group.talent_acquisition_admin
  ]
}

resource "keycloak_custom_identity_provider_mapper" "talent_acquisition_executor" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.talent_acquisition_executor_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.talent_acquisition_executor_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.talent_acquisition_executor_group
      }
    ])
  }

  depends_on = [
    keycloak_group.talent_acquisition_executor
  ]
}

# =============================================================================
# New Restricted Groups (created only in restricted mode with granular access)
# =============================================================================
resource "keycloak_group" "talent_acquisition_admin_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  name     = local.talent_acquisition_admin_new_group
}

resource "keycloak_group_roles" "talent_acquisition_admin_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.talent_acquisition_admin_new[0].id
  role_ids = [
    keycloak_role.talent_acquisition_manager.id,
    keycloak_role.talent_acquisition_backend_manager.id,
  ]
}

resource "keycloak_group" "talent_acquisition_executor_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  name     = local.talent_acquisition_executor_new_group
}

resource "keycloak_group_roles" "talent_acquisition_executor_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.talent_acquisition_executor_new[0].id
  role_ids = [
    keycloak_role.talent_acquisition_viewer.id,
    keycloak_role.talent_acquisition_backend_viewer.id,
  ]
}

# =============================================================================
# Keycloak OIDC Public Client for Talent Acquisition
# =============================================================================

resource "keycloak_openid_client" "talent_acquisition" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id

  name        = "Talent Acquisition Application"
  description = "Public OIDC client for Talent Acquisition SPA"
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
    "${local.talent_acquisition_external_url}/*",
    "${local.talent_acquisition_external_url}/auth/callback",
    "${local.talent_acquisition_external_url}/silent-renew",
    "${var.environment_base_url}/*"
  ]

  web_origins = [
    "http://localhost:3000",
    local.talent_acquisition_external_url,
    var.environment_base_url
  ]

  valid_post_logout_redirect_uris = [
    "http://localhost:3000/auth/logout",
    "${local.talent_acquisition_external_url}/*",
    "${var.environment_base_url}/*"
  ]

  login_theme = ""
}

# =============================================================================
# Protocol Mappers for Talent Acquisition Client
# =============================================================================

resource "keycloak_openid_user_realm_role_protocol_mapper" "talent_acquisition_realm_roles" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.talent_acquisition.id
  name      = "realm-roles"

  claim_name          = "roles"
  multivalued         = true
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_group_membership_protocol_mapper" "talent_acquisition_groups" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.talent_acquisition.id
  name      = "groups"

  claim_name          = "groups"
  full_path           = false
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "talent_acquisition_username" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.talent_acquisition.id
  name      = "username"

  user_attribute      = "username"
  claim_name          = "preferred_username"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "talent_acquisition_email" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.talent_acquisition.id
  name      = "email"

  user_attribute      = "email"
  claim_name          = "email"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

# =============================================================================
# Keycloak OIDC Confidential Client for Talent Acquisition Backend
# =============================================================================

resource "keycloak_openid_client" "talent_acquisition_backend" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id_backend

  name        = "Talent Acquisition Backend Application"
  description = "Confidential OIDC client for Talent Acquisition Backend"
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
# Client Roles for Talent Acquisition
# =============================================================================

resource "keycloak_role" "talent_acquisition_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.talent_acquisition.id
  name        = "manager"
  description = "Manager role for Talent Acquisition application"
}

resource "keycloak_role" "talent_acquisition_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.talent_acquisition.id
  name        = "viewer"
  description = "Viewer role for Talent Acquisition application"
}

# =============================================================================
# Client Roles for Talent Acquisition Backend
# =============================================================================

resource "keycloak_role" "talent_acquisition_backend_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.talent_acquisition_backend.id
  name        = "manager"
  description = "Manager role for Talent Acquisition Backend application"
}

resource "keycloak_role" "talent_acquisition_backend_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.talent_acquisition_backend.id
  name        = "viewer"
  description = "Viewer role for Talent Acquisition Backend application"
}

# =============================================================================
# Role Mappers - Add Talent Acquisition Backend roles to Talent Acquisition Web client scope
# =============================================================================

resource "keycloak_generic_role_mapper" "talent_acquisition_web_backend_manager" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.talent_acquisition.id
  role_id   = keycloak_role.talent_acquisition_backend_manager.id
}

resource "keycloak_generic_role_mapper" "talent_acquisition_web_backend_viewer" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.talent_acquisition.id
  role_id   = keycloak_role.talent_acquisition_backend_viewer.id
}

# =============================================================================
# Hardcoded Claim Mappers - Region
# =============================================================================

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "talent_acquisition_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.talent_acquisition.id
  name      = "region"

  claim_name       = "region"

  # TODO This is just a placeholder, we will need a variable(s) for it
  claim_value      = var.aws_region
  
  claim_value_type = "String"

  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = false
}

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "talent_acquisition_backend_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.talent_acquisition_backend.id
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
# SSM Parameters for Talent Acquisition
# =============================================================================

resource "aws_ssm_parameter" "talent_acquisition_client_id" {
  name        = "${local.ssm_prefix}/talent-acquisition/keycloak/client_id"
  type        = "String"
  value       = keycloak_openid_client.talent_acquisition.client_id
  description = "Keycloak client ID for talent-acquisition (public client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "talent_acquisition_backend_client_id" {
  name        = "${local.ssm_prefix}/talent-acquisition/keycloak/backend_client_id"
  type        = "String"
  value       = keycloak_openid_client.talent_acquisition_backend.client_id
  description = "Keycloak client ID for talent-acquisition backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "talent_acquisition_backend_client_secret" {
  name        = "${local.ssm_prefix}/talent-acquisition/keycloak/backend_client_secret"
  type        = "SecureString"
  value       = keycloak_openid_client.talent_acquisition_backend.client_secret
  description = "Keycloak client secret for talent-acquisition backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "talent_acquisition_keycloak_realm" {
  name        = "${local.ssm_prefix}/talent-acquisition/keycloak/realm"
  type        = "String"
  value       = var.keycloak_realm_name
  description = "Keycloak realm for talent-acquisition"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "talent_acquisition_keycloak_url" {
  name        = "${local.ssm_prefix}/talent-acquisition/keycloak/url"
  type        = "String"
  value       = var.keycloak_external_url
  description = "Keycloak URL for talent-acquisition"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "talent_acquisition_external_url" {
  count = local.talent_acquisition_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/talent-acquisition/external_url"
  type        = "String"
  value       = local.talent_acquisition_external_url
  description = "talent-acquisition external URL"

  tags = local.module_tags
}
