# =============================================================================
# Construct Component - Keycloak Clients
# =============================================================================

locals {
  construct_external_url = local.environment_base_url != "" ? "${local.environment_base_url}${var.construct_path}" : ""
}

# =============================================================================
# Keycloak OIDC Public Client for Construct
# =============================================================================

resource "keycloak_openid_client" "construct" {
  count    = var.enable_construct ? 1 : 0
  realm_id = local.keycloak_realm_name

  client_id   = "construct-web-core"
  name        = "Construct Application"
  description = "Public OIDC client for Construct SPA"
  enabled     = true

  # Public client - no client secret (suitable for SPAs)
  access_type                  = "PUBLIC"
  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = true
  service_accounts_enabled     = false

  # Disable full scope, roles are assigned via keycloak_generic_role_mapper
  full_scope_allowed = false

  # PKCE is required for public clients
  pkce_code_challenge_method = local.keycloak_pkce_enabled_for_apps ? "S256" : ""

  valid_redirect_uris = [
    "http://localhost:3000/auth/callback",
    "${local.construct_external_url}/*",
    "${local.construct_external_url}/auth/callback",
    "${local.construct_external_url}/silent-renew",
    "${local.environment_base_url}/*",
    var.construct_vscode_callback_uri
  ]

  web_origins = [
    "http://localhost:3000",
    local.construct_external_url,
    local.environment_base_url
  ]

  valid_post_logout_redirect_uris = [
    "http://localhost:3000/auth/logout",
    "${local.construct_external_url}/*",
    "${local.environment_base_url}/*"
  ]

  login_theme = ""
}

# =============================================================================
# Keycloak OIDC Confidential Client for Construct Backend
# =============================================================================

resource "keycloak_openid_client" "construct_backend" {
  count    = var.enable_construct ? 1 : 0
  realm_id = local.keycloak_realm_name

  client_id   = "construct-backend-core"
  name        = "Construct Backend Application"
  description = "Confidential OIDC client for Construct Backend"
  enabled     = true

  # Confidential client - has client secret
  access_type                  = "CONFIDENTIAL"
  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  service_accounts_enabled     = true

  # Enable Standard Token Exchange
  standard_token_exchange_enabled = true

  # Disable full scope, roles are assigned via keycloak_generic_role_mapper
  full_scope_allowed = false

  valid_redirect_uris = [
    "http://localhost:3000/auth/callback"
  ]
  web_origins = []
}

# =============================================================================
# Client Roles for Construct
# =============================================================================

resource "keycloak_role" "construct_manager" {
  count       = var.enable_construct ? 1 : 0
  realm_id    = local.keycloak_realm_name
  client_id   = keycloak_openid_client.construct[0].id
  name        = "manager"
  description = "Manager role for Construct application"
}

resource "keycloak_role" "construct_viewer" {
  count       = var.enable_construct ? 1 : 0
  realm_id    = local.keycloak_realm_name
  client_id   = keycloak_openid_client.construct[0].id
  name        = "viewer"
  description = "Viewer role for Construct application"
}

# =============================================================================
# Client Roles for Construct Backend
# =============================================================================

resource "keycloak_role" "construct_backend_manager" {
  count       = var.enable_construct ? 1 : 0
  realm_id    = local.keycloak_realm_name
  client_id   = keycloak_openid_client.construct_backend[0].id
  name        = "manager"
  description = "Manager role for Construct Backend application"
}

resource "keycloak_role" "construct_backend_viewer" {
  count       = var.enable_construct ? 1 : 0
  realm_id    = local.keycloak_realm_name
  client_id   = keycloak_openid_client.construct_backend[0].id
  name        = "viewer"
  description = "Viewer role for Construct Backend application"
}

# =============================================================================
# Role Mappers - Add Construct Backend roles to Construct Web client scope
# =============================================================================

resource "keycloak_generic_role_mapper" "construct_web_backend_manager" {
  count     = var.enable_construct ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.construct[0].id
  role_id   = keycloak_role.construct_backend_manager[0].id
}

resource "keycloak_generic_role_mapper" "construct_web_backend_viewer" {
  count     = var.enable_construct ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.construct[0].id
  role_id   = keycloak_role.construct_backend_viewer[0].id
}

# =============================================================================
# Protocol Mappers for Construct Client
# =============================================================================

resource "keycloak_openid_user_realm_role_protocol_mapper" "construct_realm_roles" {
  count     = var.enable_construct ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.construct[0].id
  name      = "realm-roles"

  claim_name          = "roles"
  multivalued         = true
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_group_membership_protocol_mapper" "construct_groups" {
  count     = var.enable_construct ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.construct[0].id
  name      = "groups"

  claim_name          = "groups"
  full_path           = false
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "construct_username" {
  count     = var.enable_construct ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.construct[0].id
  name      = "username"

  user_attribute      = "username"
  claim_name          = "preferred_username"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "construct_email" {
  count     = var.enable_construct ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.construct[0].id
  name      = "email"

  user_attribute      = "email"
  claim_name          = "email"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

# =============================================================================
# Hardcoded Claim Mappers - Region
# =============================================================================

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "construct_region" {
  count     = var.enable_construct ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.construct[0].id
  name      = "region"

  claim_name       = "region"
  claim_value      = var.aws_region
  claim_value_type = "String"

  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = false
}

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "construct_backend_region" {
  count     = var.enable_construct ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.construct_backend[0].id
  name      = "region"

  claim_name       = "region"
  claim_value      = var.aws_region
  claim_value_type = "String"

  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = false
}

# =============================================================================
# SSM Parameters for Construct
# =============================================================================

resource "aws_ssm_parameter" "construct_client_id" {
  count       = var.enable_construct ? 1 : 0
  name        = "${local.ssm_prefix}/construct/keycloak/client_id"
  type        = "String"
  value       = keycloak_openid_client.construct[0].client_id
  description = "Keycloak client ID for construct (public client)"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "construct_backend_client_id" {
  count       = var.enable_construct ? 1 : 0
  name        = "${local.ssm_prefix}/construct/keycloak/backend_client_id"
  type        = "String"
  value       = keycloak_openid_client.construct_backend[0].client_id
  description = "Keycloak client ID for construct backend (confidential client)"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "construct_backend_client_secret" {
  count       = var.enable_construct ? 1 : 0
  name        = "${local.ssm_prefix}/construct/keycloak/backend_client_secret"
  type        = "SecureString"
  value       = keycloak_openid_client.construct_backend[0].client_secret
  description = "Keycloak client secret for construct backend (confidential client)"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "construct_keycloak_realm" {
  count       = var.enable_construct ? 1 : 0
  name        = "${local.ssm_prefix}/construct/keycloak/realm"
  type        = "String"
  value       = local.keycloak_realm_name
  description = "Keycloak realm for construct"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "construct_keycloak_url" {
  count       = var.enable_construct ? 1 : 0
  name        = "${local.ssm_prefix}/construct/keycloak/url"
  type        = "String"
  value       = local.keycloak_external_url
  description = "Keycloak URL for construct"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "construct_external_url" {
  count = var.enable_construct && local.construct_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/construct/external_url"
  type        = "String"
  value       = local.construct_external_url
  description = "Construct external URL"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "construct_pkce_client_id" {
  count       = var.enable_construct ? 1 : 0
  name        = "${local.ssm_prefix}/construct/keycloak/pkce_client_id"
  type        = "String"
  value       = keycloak_openid_client.construct[0].client_id
  description = "PKCE client ID for Construct"

  tags = local.common_tags
}
