# =============================================================================
# Control Plane Submodule - Main Configuration
# =============================================================================
# This submodule creates the Keycloak OIDC clients and related configuration
# for the Control Plane (Super Admin) application.
#
# Clients:
#   - control-plane-web-core    : Public OIDC client for the Control Plane SPA
#   - control-plane-backend-core: Confidential OIDC client for the backend API
# =============================================================================

# =============================================================================
# Local Values
# =============================================================================

locals {
  ssm_prefix = "/${var.environment_name}/riai"

  # IDP access gate role name — derived from the IDP alias
  authorized_idp_role_name = "authorized_${var.oidc_identity_provider_alias}"

  # Control Plane external URLs
  control_plane_external_url         = var.environment_base_url != "" ? "${var.environment_base_url}${var.control_plane_path}" : ""
  control_plane_backend_external_url = var.environment_base_url != "" ? "${var.environment_base_url}${var.control_plane_backend_path}" : ""

  # Control Plane Keycloak role/group names
  control_plane_admin_role     = "${var.keycloak_name_prefix}-control_plane-${var.keycloak_name_env_code}-cp_admin"
  control_plane_admin_group    = "${var.keycloak_name_prefix}-control_plane-${var.keycloak_name_env_code}-cp_admin"
  control_plane_operator_role  = "${var.keycloak_name_prefix}-control_plane-${var.keycloak_name_env_code}-cp_operator"
  control_plane_operator_group = "${var.keycloak_name_prefix}-control_plane-${var.keycloak_name_env_code}-cp_operator"

  # New group names for RIAI-9167 (granular env access, no realm role)
  control_plane_admin_new_group    = "control_plane-cp_admin"
  control_plane_operator_new_group = "control_plane-cp_operator"

  # Module-specific tags
  module_tags = merge(var.tags, {
    Application = "control-plane"
  })
}

# =============================================================================
# Control Plane Realm Roles, Groups, and External OIDC Mappers
# =============================================================================

# authorized_idp role lookup
data "keycloak_role" "authorized_idp" {
  count    = var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  name     = local.authorized_idp_role_name
}

# workspace_admin role lookup (from secgov)
# Used by cross-products for restricted mode group assignments
data "keycloak_openid_client" "secgov_backend_core" {
  realm_id  = var.keycloak_realm_name
  client_id = "sec-gov-control-plane-backend-core"
}

data "keycloak_role" "workspace_admin" {
  realm_id  = var.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core.id
  name      = "workspace-admin"
}

resource "keycloak_role" "control_plane_admin" {
  realm_id    = var.keycloak_realm_name
  name        = local.control_plane_admin_role
  description = "Realm role for Control Plane administrators"
}

resource "keycloak_group" "control_plane_admin" {
  realm_id = var.keycloak_realm_name
  name     = local.control_plane_admin_group
}

resource "keycloak_group_roles" "control_plane_admin" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.control_plane_admin.id
  role_ids = compact([
    keycloak_role.control_plane_admin.id,
    keycloak_role.control_plane_manager.id,
    keycloak_role.control_plane_backend_manager.id,
    var.enable_granular_env_access ? data.keycloak_role.authorized_idp[0].id : null,
    (var.keycloak_default_group_mode != "permissive" || !var.enable_granular_env_access) ? data.keycloak_role.workspace_admin[0].id : null,
  ])
}

resource "keycloak_role" "control_plane_operator" {
  realm_id    = var.keycloak_realm_name
  name        = local.control_plane_operator_role
  description = "Realm role for Control Plane operators"
}

resource "keycloak_group" "control_plane_operator" {
  realm_id = var.keycloak_realm_name
  name     = local.control_plane_operator_group
}

resource "keycloak_group_roles" "control_plane_operator" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.control_plane_operator.id
  role_ids = compact([
    keycloak_role.control_plane_operator.id,
    keycloak_role.control_plane_viewer.id,
    keycloak_role.control_plane_backend_viewer.id,
    var.enable_granular_env_access ? data.keycloak_role.authorized_idp[0].id : null,
    (var.keycloak_default_group_mode != "permissive" || !var.enable_granular_env_access) ? data.keycloak_role.workspace_admin[0].id : null,
  ])
}

resource "keycloak_custom_identity_provider_mapper" "control_plane_admin" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.control_plane_admin_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.control_plane_admin_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.control_plane_admin_group
      }
    ])
  }

  depends_on = [keycloak_group.control_plane_admin]
}

resource "keycloak_custom_identity_provider_mapper" "control_plane_operator" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.control_plane_operator_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.control_plane_operator_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.control_plane_operator_group
      }
    ])
  }

  depends_on = [keycloak_group.control_plane_operator]
}

# =============================================================================
# New Groups for Granular Environment Access (RIAI-9167)
# Format: <product>-<groupname>
# Old groups are preserved. Realm roles are NOT assigned to new groups.
# =============================================================================

resource "keycloak_group" "control_plane_admin_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  name     = local.control_plane_admin_new_group
}

resource "keycloak_group_roles" "control_plane_admin_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.control_plane_admin_new[0].id
  role_ids = [
    keycloak_role.control_plane_manager.id,
    keycloak_role.control_plane_backend_manager.id,
  ]
}

resource "keycloak_group" "control_plane_operator_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  name     = local.control_plane_operator_new_group
}

resource "keycloak_group_roles" "control_plane_operator_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.control_plane_operator_new[0].id
  role_ids = [
    keycloak_role.control_plane_viewer.id,
    keycloak_role.control_plane_backend_viewer.id,
  ]
}

# =============================================================================
# Keycloak OIDC Public Client for Control Plane Web
# =============================================================================

resource "keycloak_openid_client" "control_plane_web" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id

  name        = "Control Plane Application"
  description = "Public OIDC client for Control Plane SPA"
  enabled     = true

  # Public client - no client secret (suitable for SPAs)
  access_type                  = "PUBLIC"
  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = true
  service_accounts_enabled     = false

  # Disable full scope; roles are assigned via keycloak_generic_role_mapper
  full_scope_allowed = false

  # PKCE is required for public clients
  pkce_code_challenge_method = var.pkce_code_challenge_method

  valid_redirect_uris = compact([
    "http://localhost:3001/auth/callback",
    local.control_plane_external_url != "" ? "${local.control_plane_external_url}/*" : "",
    local.control_plane_external_url != "" ? "${local.control_plane_external_url}/auth/callback" : "",
    var.environment_base_url != "" ? "${var.environment_base_url}/*" : "",
  ])

  web_origins = compact([
    "http://localhost:3001",
    local.control_plane_external_url,
    var.environment_base_url,
  ])

  valid_post_logout_redirect_uris = compact([
    "http://localhost:3001/",
    local.control_plane_external_url != "" ? "${local.control_plane_external_url}/*" : "",
    var.environment_base_url != "" ? "${var.environment_base_url}/*" : "",
  ])

  login_theme = ""
}

# =============================================================================
# Protocol Mappers for Control Plane Web Client
# =============================================================================

resource "keycloak_openid_user_realm_role_protocol_mapper" "control_plane_realm_roles" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_plane_web.id
  name      = "realm-roles"

  claim_name          = "roles"
  multivalued         = true
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_group_membership_protocol_mapper" "control_plane_groups" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_plane_web.id
  name      = "groups"

  claim_name          = "groups"
  full_path           = false
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "control_plane_username" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_plane_web.id
  name      = "username"

  user_attribute      = "username"
  claim_name          = "preferred_username"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "control_plane_email" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_plane_web.id
  name      = "email"

  user_attribute      = "email"
  claim_name          = "email"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "control_plane_web_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_plane_web.id
  name      = "region"

  claim_name       = "region"
  claim_value      = var.aws_region
  claim_value_type = "String"

  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = false
}

# =============================================================================
# Keycloak OIDC Confidential Client for Control Plane Backend
# =============================================================================

resource "keycloak_openid_client" "control_plane_backend" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id_backend

  name        = "Control Plane Backend Application"
  description = "Confidential OIDC client for Control Plane Backend"
  enabled     = true

  # Confidential client - has client secret
  access_type                  = "CONFIDENTIAL"
  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  service_accounts_enabled     = true

  # Enable Standard Token Exchange
  standard_token_exchange_enabled = true

  # Full scope allowed for confidential backend client
  full_scope_allowed = true

  valid_redirect_uris = compact([
    "http://localhost:3001/auth/callback",
    local.control_plane_backend_external_url != "" ? "${local.control_plane_backend_external_url}/auth/callback" : "",
  ])

  web_origins = []
}

# =============================================================================
# Protocol Mappers for Control Plane Backend Client
# =============================================================================

resource "keycloak_openid_audience_protocol_mapper" "control_plane_backend_audience" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_plane_backend.id
  name      = "control-plane-backend-core-audience"

  included_client_audience = var.keycloak_client_id_backend
  add_to_id_token          = false
  add_to_access_token      = true
}

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "control_plane_backend_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_plane_backend.id
  name      = "region"

  claim_name       = "region"
  claim_value      = var.aws_region
  claim_value_type = "String"

  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = false
}

# =============================================================================
# Client Roles for Control Plane Web
# =============================================================================

resource "keycloak_role" "control_plane_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.control_plane_web.id
  name        = "manager"
  description = "Manager role for Control Plane application"
}

resource "keycloak_role" "control_plane_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.control_plane_web.id
  name        = "viewer"
  description = "Viewer role for Control Plane application"
}

# =============================================================================
# Client Roles for Control Plane Backend
# =============================================================================

resource "keycloak_role" "control_plane_backend_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.control_plane_backend.id
  name        = "manager"
  description = "Manager role for Control Plane Backend application"
}

resource "keycloak_role" "control_plane_backend_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.control_plane_backend.id
  name        = "viewer"
  description = "Viewer role for Control Plane Backend application"
}

resource "keycloak_role" "control_plane_opa_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.control_plane_backend.id
  name        = "control-plane-opa-manager"
  description = "OPA Manager role for Control Plane Backend application"
}

# =============================================================================
# Role Mappers - Add Control Plane Backend roles to Web client scope
# =============================================================================

resource "keycloak_generic_role_mapper" "control_plane_web_backend_manager" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_plane_web.id
  role_id   = keycloak_role.control_plane_backend_manager.id
}

resource "keycloak_generic_role_mapper" "control_plane_web_backend_viewer" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.control_plane_web.id
  role_id   = keycloak_role.control_plane_backend_viewer.id
}

# =============================================================================
# SSM Parameters for Control Plane
# =============================================================================

resource "aws_ssm_parameter" "control_plane_client_id" {
  name        = "${local.ssm_prefix}/control-plane/keycloak/client_id"
  type        = "String"
  value       = keycloak_openid_client.control_plane_web.client_id
  description = "Keycloak client ID for control-plane web (public client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "control_plane_backend_client_id" {
  name        = "${local.ssm_prefix}/control-plane/keycloak/backend_client_id"
  type        = "String"
  value       = keycloak_openid_client.control_plane_backend.client_id
  description = "Keycloak client ID for control-plane backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "control_plane_backend_client_secret" {
  name        = "${local.ssm_prefix}/control-plane/keycloak/backend_client_secret"
  type        = "SecureString"
  value       = keycloak_openid_client.control_plane_backend.client_secret
  description = "Keycloak client secret for control-plane backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "control_plane_keycloak_realm" {
  name        = "${local.ssm_prefix}/control-plane/keycloak/realm"
  type        = "String"
  value       = var.keycloak_realm_name
  description = "Keycloak realm for control-plane"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "control_plane_keycloak_url" {
  name        = "${local.ssm_prefix}/control-plane/keycloak/url"
  type        = "String"
  value       = var.keycloak_external_url
  description = "Keycloak URL for control-plane"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "control_plane_external_url" {
  count = local.control_plane_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/control-plane/external_url"
  type        = "String"
  value       = local.control_plane_external_url
  description = "Control Plane web external URL"

  tags = local.module_tags
}
