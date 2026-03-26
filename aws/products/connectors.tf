# =============================================================================
# Connectors Component - Keycloak Realm Roles, Groups and Identity Provider Mappers
# =============================================================================

locals {
  connector_admin_role     = "${var.keycloak_name_prefix}-connector-${var.keycloak_name_env_code}-conn_admin"
  connector_admin_group    = "${var.keycloak_name_prefix}-connector-${var.keycloak_name_env_code}-conn_admin"
  connector_executor_role  = "${var.keycloak_name_prefix}-connector-${var.keycloak_name_env_code}-conn_executor"
  connector_executor_group = "${var.keycloak_name_prefix}-connector-${var.keycloak_name_env_code}-conn_executor"
}

resource "keycloak_role" "connector_admin" {
  count       = var.enable_connectors ? 1 : 0
  realm_id    = local.keycloak_realm_name
  name        = local.connector_admin_role
  description = "Realm role for Connectors admins"
}

resource "keycloak_group" "connector_admin" {
  count    = var.enable_connectors ? 1 : 0
  realm_id = local.keycloak_realm_name
  name     = local.connector_admin_group
}

resource "keycloak_group_roles" "connector_admin" {
  count    = var.enable_connectors ? 1 : 0
  realm_id = local.keycloak_realm_name
  group_id = keycloak_group.connector_admin[0].id
  role_ids = [
    keycloak_role.connector_admin[0].id
  ]
}

resource "keycloak_attribute_to_role_identity_provider_mapper" "connector_admin" {
  count                   = var.enable_connectors && local.keycloak_enable_oidc_mappers ? 1 : 0
  realm                   = local.keycloak_realm_name
  name                    = "${local.connector_admin_role}-role-mapper"
  identity_provider_alias = var.oidc_identity_provider_alias
  role                    = local.connector_admin_role
  claim_name              = "roles"
  claim_value             = local.connector_admin_role

  extra_config = {
    syncMode = var.oidc_identity_provider_mapper_sync_mode
  }

  depends_on = [
    keycloak_role.connector_admin
  ]
}

resource "keycloak_custom_identity_provider_mapper" "connector_admin" {
  count                    = var.enable_connectors && local.keycloak_enable_oidc_mappers ? 1 : 0
  realm                    = local.keycloak_realm_name
  name                     = "${local.connector_admin_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.connector_admin_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.connector_admin_group
      }
    ])
  }

  depends_on = [
    keycloak_group.connector_admin
  ]
}

resource "keycloak_role" "connector_executor" {
  count       = var.enable_connectors ? 1 : 0
  realm_id    = local.keycloak_realm_name
  name        = local.connector_executor_role
  description = "Realm role for Connectors executors"
}

resource "keycloak_group" "connector_executor" {
  count    = var.enable_connectors ? 1 : 0
  realm_id = local.keycloak_realm_name
  name     = local.connector_executor_group
}

resource "keycloak_group_roles" "connector_executor" {
  count    = var.enable_connectors ? 1 : 0
  realm_id = local.keycloak_realm_name
  group_id = keycloak_group.connector_executor[0].id
  role_ids = [
    keycloak_role.connector_executor[0].id
  ]
}

resource "keycloak_attribute_to_role_identity_provider_mapper" "connector_executor" {
  count                   = var.enable_connectors && local.keycloak_enable_oidc_mappers ? 1 : 0
  realm                   = local.keycloak_realm_name
  name                    = "${local.connector_executor_role}-role-mapper"
  identity_provider_alias = var.oidc_identity_provider_alias
  role                    = local.connector_executor_role
  claim_name              = "roles"
  claim_value             = local.connector_executor_role

  extra_config = {
    syncMode = var.oidc_identity_provider_mapper_sync_mode
  }

  depends_on = [
    keycloak_role.connector_executor
  ]
}

resource "keycloak_custom_identity_provider_mapper" "connector_executor" {
  count                    = var.enable_connectors && local.keycloak_enable_oidc_mappers ? 1 : 0
  realm                    = local.keycloak_realm_name
  name                     = "${local.connector_executor_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.connector_executor_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.connector_executor_group
      }
    ])
  }

  depends_on = [
    keycloak_group.connector_executor
  ]
}

# =============================================================================
# Keycloak OIDC Confidential Client for Connectors Backend
# =============================================================================

resource "keycloak_openid_client" "connectors_backend" {
  count     = var.enable_connectors ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = "connectors-backend-core"

  name        = "Connectors Backend Application"
  description = "Confidential OIDC client for Connectors Backend"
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
# Client Roles for Connectors Backend
# =============================================================================

resource "keycloak_role" "connectors_backend_manager" {
  count       = var.enable_connectors ? 1 : 0
  realm_id    = local.keycloak_realm_name
  client_id   = keycloak_openid_client.connectors_backend[0].id
  name        = "manager"
  description = "Manager role for Connectors Backend application"
}

resource "keycloak_role" "connectors_backend_viewer" {
  count       = var.enable_connectors ? 1 : 0
  realm_id    = local.keycloak_realm_name
  client_id   = keycloak_openid_client.connectors_backend[0].id
  name        = "viewer"
  description = "Viewer role for Connectors Backend application"
}

# =============================================================================
# Backend Client Identity Provider Mappers
# =============================================================================

resource "keycloak_attribute_to_role_identity_provider_mapper" "connector_admin_backend" {
  count                   = var.enable_connectors && local.keycloak_enable_oidc_mappers ? 1 : 0
  realm                   = local.keycloak_realm_name
  name                    = "${local.connector_admin_role}-backend-role-mapper"
  identity_provider_alias = var.oidc_identity_provider_alias
  role                    = "${keycloak_openid_client.connectors_backend[0].client_id}.${keycloak_role.connectors_backend_manager[0].name}"
  claim_name              = "roles"
  claim_value             = local.connector_admin_role

  extra_config = {
    syncMode = var.oidc_identity_provider_mapper_sync_mode
  }

  depends_on = [
    keycloak_role.connectors_backend_manager
  ]
}

resource "keycloak_attribute_to_role_identity_provider_mapper" "connector_executor_backend" {
  count                   = var.enable_connectors && local.keycloak_enable_oidc_mappers ? 1 : 0
  realm                   = local.keycloak_realm_name
  name                    = "${local.connector_executor_role}-backend-role-mapper"
  identity_provider_alias = var.oidc_identity_provider_alias
  role                    = "${keycloak_openid_client.connectors_backend[0].client_id}.${keycloak_role.connectors_backend_viewer[0].name}"
  claim_name              = "roles"
  claim_value             = local.connector_executor_role

  extra_config = {
    syncMode = var.oidc_identity_provider_mapper_sync_mode
  }

  depends_on = [
    keycloak_role.connectors_backend_viewer
  ]
}

# =============================================================================
# SSM Parameters for Connectors Backend
# =============================================================================

resource "aws_ssm_parameter" "connectors_backend_client_id" {
  count       = var.enable_connectors ? 1 : 0
  name        = "${local.ssm_prefix}/connectors/keycloak/backend_client_id"
  type        = "String"
  value       = keycloak_openid_client.connectors_backend[0].client_id
  description = "Keycloak client ID for connectors backend (confidential client)"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "connectors_backend_client_secret" {
  count       = var.enable_connectors ? 1 : 0
  name        = "${local.ssm_prefix}/connectors/keycloak/backend_client_secret"
  type        = "SecureString"
  value       = keycloak_openid_client.connectors_backend[0].client_secret
  description = "Keycloak client secret for connectors backend (confidential client)"

  tags = local.common_tags
}
