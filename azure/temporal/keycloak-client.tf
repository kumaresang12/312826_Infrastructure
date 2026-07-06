# =============================================================================
# Keycloak OIDC Client Configuration for Temporal (Azure)
# =============================================================================
# This file creates and manages the Temporal OIDC client in Keycloak using the
# keycloak/keycloak OpenTofu provider. The realm/client logic is cloud-agnostic
# and unchanged from aws/temporal/keycloak-client.tf — only the client-secret
# handover moves from SSM Parameter Store to the Key Vault.
#
# The Keycloak admin credentials, external URL and realm name come from the
# handover Key Vault (published by azure/keycloak) + the admin password
# variable, resolved in kv-inputs.tf and consumed by the keycloak provider in
# main.tf.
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

  frontchannel_logout_enabled         = true
  backchannel_logout_session_required = true

  login_theme = ""

  access_token_lifespan = "300"
}

# =============================================================================
# Protocol Mappers for Temporal Client
# =============================================================================

resource "keycloak_openid_user_realm_role_protocol_mapper" "temporal_realm_roles" {
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.temporal.id
  name      = "realm-roles"

  claim_name          = "roles"
  multivalued         = true
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_group_membership_protocol_mapper" "temporal_groups" {
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.temporal.id
  name      = "groups"

  claim_name          = "groups"
  full_path           = false
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "temporal_username" {
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.temporal.id
  name      = "username"

  user_attribute      = "username"
  claim_name          = "preferred_username"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "temporal_email" {
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.temporal.id
  name      = "email"

  user_attribute      = "email"
  claim_name          = "email"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

# =============================================================================
# Key Vault handover for the Temporal Keycloak client
# =============================================================================
# Store the client id/secret in the shared Key Vault (parallels the AWS SSM
# parameters /${env}/riai/temporal/keycloak/{client_id,client_secret}) for use
# by downstream application deployments.
resource "azurerm_key_vault_secret" "temporal_client_id" {
  count = var.publish_handover_outputs ? 1 : 0

  key_vault_id = data.azurerm_key_vault.handover.id
  name         = "${local.kv_prefix}-temporal-keycloak-client-id"
  value        = keycloak_openid_client.temporal.client_id
  content_type = "text/plain"
  tags         = local.common_tags
}

resource "azurerm_key_vault_secret" "temporal_client_secret" {
  count = var.publish_handover_outputs ? 1 : 0

  key_vault_id = data.azurerm_key_vault.handover.id
  name         = "${local.kv_prefix}-temporal-keycloak-client-secret"
  value        = keycloak_openid_client.temporal.client_secret
  content_type = "text/plain"
  tags         = local.common_tags
}
