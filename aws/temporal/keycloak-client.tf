# =============================================================================
# Keycloak OIDC Client Configuration for Temporal
# =============================================================================
# This file creates and manages the Temporal OIDC client in Keycloak using
# the keycloak/keycloak OpenTofu provider. This approach allows Temporal to
# manage its own Keycloak client independently from the Keycloak pipeline.
#
# The Keycloak admin credentials and URL are read from SSM parameters that
# were created by the Keycloak pipeline.
# =============================================================================

# =============================================================================
# Keycloak OIDC Client for Temporal
# =============================================================================

resource "keycloak_openid_client" "temporal" {
  realm_id  = local.keycloak_realm_name
  client_id = var.keycloak_client_id

  name        = "Temporal Workflow Platform"
  description = "OIDC client for Temporal Web UI and API authentication"
  enabled     = true

  access_type                  = "CONFIDENTIAL"
  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = true
  service_accounts_enabled     = true

  valid_redirect_uris = [
    "${local.temporal_external_url}/*",
    "${local.temporal_external_url}/auth/sso/callback"
  ]

  web_origins = [
    local.temporal_external_url,
    local.environment_base_url
  ]

  valid_post_logout_redirect_uris = [
    "${local.temporal_external_url}/*"
  ]

  frontchannel_logout_enabled = true
  backchannel_logout_session_required = true

  login_theme = ""

  extra_config = {
    "access.token.lifespan" = "300"
  }
}

# =============================================================================
# Protocol Mappers for Temporal Client
# =============================================================================

resource "keycloak_openid_user_realm_role_protocol_mapper" "temporal_realm_roles" {
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.temporal.id
  name      = "realm-roles"

  claim_name       = "roles"
  multivalued      = true
  add_to_id_token  = true
  add_to_access_token = true
  add_to_userinfo  = true
}

resource "keycloak_openid_group_membership_protocol_mapper" "temporal_groups" {
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.temporal.id
  name      = "groups"

  claim_name       = "groups"
  full_path        = false
  add_to_id_token  = true
  add_to_access_token = true
  add_to_userinfo  = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "temporal_username" {
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.temporal.id
  name      = "username"

  user_attribute   = "username"
  claim_name       = "preferred_username"
  claim_value_type = "String"
  add_to_id_token  = true
  add_to_access_token = true
  add_to_userinfo  = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "temporal_email" {
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.temporal.id
  name      = "email"

  user_attribute   = "email"
  claim_name       = "email"
  claim_value_type = "String"
  add_to_id_token  = true
  add_to_access_token = true
  add_to_userinfo  = true
}

# =============================================================================
# SSM Parameter for Temporal Client Secret
# =============================================================================
# Store the client secret in SSM for use by Temporal Helm deployment

resource "aws_ssm_parameter" "temporal_client_id" {
  name        = "${local.ssm_prefix}/temporal/keycloak/client_id"
  type        = "String"
  value       = keycloak_openid_client.temporal.client_id
  description = "Keycloak client ID for Temporal"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "temporal_client_secret" {
  name        = "${local.ssm_prefix}/temporal/keycloak/client_secret"
  type        = "SecureString"
  value       = keycloak_openid_client.temporal.client_secret
  description = "Keycloak client secret for Temporal (managed by Temporal pipeline)"

  tags = local.common_tags
}

# =============================================================================
# Outputs for Keycloak Client
# =============================================================================

output "keycloak_client_id" {
  description = "Keycloak client ID for Temporal"
  value       = keycloak_openid_client.temporal.client_id
}

output "keycloak_client_secret" {
  description = "Keycloak client secret for Temporal"
  value       = keycloak_openid_client.temporal.client_secret
  sensitive   = true
}

output "keycloak_client_secret_ssm_path" {
  description = "SSM parameter path for Temporal Keycloak client secret"
  value       = aws_ssm_parameter.temporal_client_secret.name
}
