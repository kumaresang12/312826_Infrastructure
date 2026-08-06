# =============================================================================
# Temporal Module - Handover Inputs from Key Vault (Azure)
# =============================================================================
# Replaces the AWS temporal ssm-inputs.tf (which read /${env}/riai/eks/*,
# /vpc/*, /alb/*, /aurora/*, /keycloak/*, /environment/* via
# data "aws_ssm_parameter"). Reads the AKS, PostgreSQL and Keycloak coordinates
# that azure/foundation, azure/aurora and azure/keycloak published to the shared
# Key Vault.
#
# Secret-name convention (azure/parameter-store):
#   ${environment_name}-${client_id}-<category>-<key>
#   AWS "eks" -> "aks";  AWS "aurora" -> "postgres".
#
# NOTE: unlike AWS (where foundation published /environment/domain_name), the
# Azure foundation does not publish a domain, so domain_name is supplied via a
# variable (the workflow passes vars.DOMAIN_NAME).
# =============================================================================

locals {
  kv_aks_prefix      = "${var.environment_name}-${var.client_id}-aks"
  kv_postgres_prefix = "${var.environment_name}-${var.client_id}-postgres"
  kv_keycloak_prefix = "${var.environment_name}-${var.client_id}-keycloak"

  aks_input_keys = var.read_aks_from_key_vault ? {
    cluster_name   = "${local.kv_aks_prefix}-cluster-name"
    resource_group = "${local.kv_aks_prefix}-resource-group"
  } : {}

  postgres_input_keys = var.use_postgres_kv ? {
    host          = "${local.kv_postgres_prefix}-host"
    database_name = "${local.kv_postgres_prefix}-database-name"
    admin_login   = "${local.kv_postgres_prefix}-administrator-login"
  } : {}

  # Keycloak coordinates published by azure/keycloak (kv-outputs.tf). Required
  # by the keycloak provider to create the Temporal OIDC client.
  keycloak_input_keys = var.use_keycloak_kv ? {
    external_url = "${local.kv_keycloak_prefix}-external-url"
    realm_name   = "${local.kv_keycloak_prefix}-realm-name"
    realm_url    = "${local.kv_keycloak_prefix}-realm-url"
    admin_user   = "${local.kv_keycloak_prefix}-administrator-user"
  } : {}

  # Backend end-to-end TLS material published by azure/foundation (azure-362).
  kv_appgw_prefix = "${var.environment_name}-${var.client_id}-app-gateway"
  backend_tls_input_keys = var.enable_backend_https ? {
    cert_pem = "${local.kv_appgw_prefix}-backend-cert-pem"
    key_pem  = "${local.kv_appgw_prefix}-backend-cert-key-pem"
  } : {}
}

# Shared handover Key Vault (also used by kv-outputs.tf).
data "azurerm_key_vault" "handover" {
  name                = var.key_vault_name
  resource_group_name = var.key_vault_resource_group_name
}

data "azurerm_key_vault_secret" "aks" {
  for_each = local.aks_input_keys

  name         = each.value
  key_vault_id = data.azurerm_key_vault.handover.id
}

data "azurerm_key_vault_secret" "postgres" {
  for_each = local.postgres_input_keys

  name         = each.value
  key_vault_id = data.azurerm_key_vault.handover.id
}

data "azurerm_key_vault_secret" "keycloak" {
  for_each = local.keycloak_input_keys

  name         = each.value
  key_vault_id = data.azurerm_key_vault.handover.id
}

data "azurerm_key_vault_secret" "backend_tls" {
  for_each = local.backend_tls_input_keys

  name         = each.value
  key_vault_id = data.azurerm_key_vault.handover.id
}

# -----------------------------------------------------------------------------
# Resolved Inputs
# -----------------------------------------------------------------------------
locals {
  # AKS coordinates for the kubernetes/helm/kubectl providers (main.tf).
  aks_cluster_name   = var.read_aks_from_key_vault ? data.azurerm_key_vault_secret.aks["cluster_name"].value : var.aks_cluster_name_override
  aks_resource_group = var.read_aks_from_key_vault ? data.azurerm_key_vault_secret.aks["resource_group"].value : var.aks_resource_group_override

  # PostgreSQL (Flexible Server) connection coordinates. The admin PASSWORD is
  # passed as a secret (TF_VAR_postgresql_password), matching the AWS module;
  # host/database/login come from the handover vault.
  aurora_endpoint      = var.use_postgres_kv ? data.azurerm_key_vault_secret.postgres["host"].value : var.aurora_endpoint
  postgres_database    = var.use_postgres_kv ? data.azurerm_key_vault_secret.postgres["database_name"].value : "postgres"
  postgres_admin_login = var.use_postgres_kv ? data.azurerm_key_vault_secret.postgres["admin_login"].value : var.postgresql_user

  # =============================================================================
  # Keycloak Provider Configuration (used by keycloak/keycloak provider)
  # NOTE: keycloak_admin_password comes from variable (workflow secrets).
  # =============================================================================
  keycloak_external_url   = var.use_keycloak_kv ? data.azurerm_key_vault_secret.keycloak["external_url"].value : var.keycloak_external_url
  keycloak_admin_user     = var.use_keycloak_kv ? data.azurerm_key_vault_secret.keycloak["admin_user"].value : var.keycloak_admin_user
  keycloak_admin_password = var.keycloak_admin_password
  keycloak_realm_name     = var.use_keycloak_kv ? data.azurerm_key_vault_secret.keycloak["realm_name"].value : var.keycloak_realm_name

  # =============================================================================
  # Dynamic URL Derivation (parallels the AWS ssm-inputs.tf locals)
  # Pattern: https://{environment_name}.{domain_name}/temporal
  # =============================================================================
  resolved_domain_name = var.domain_name
  url_protocol         = var.enable_https ? "https" : "http"

  # Base URL for the environment (e.g., https://devops03.app-coe.com)
  environment_base_url = (
    local.resolved_domain_name != ""
    ? "${local.url_protocol}://${var.environment_name}.${local.resolved_domain_name}"
    : ""
  )

  # Temporal external URL for SSO callbacks and external access.
  temporal_external_url = local.resolved_domain_name != "" ? "${local.environment_base_url}/temporal" : ""

  # Keycloak realm URL for OIDC configuration.
  # Priority: 1) Key Vault handover, 2) explicit variable, 3) derived from domain.
  keycloak_realm_url = (
    var.use_keycloak_kv
    ? data.azurerm_key_vault_secret.keycloak["realm_url"].value
    : (var.keycloak_realm_url != ""
      ? var.keycloak_realm_url
      : (local.resolved_domain_name != ""
        ? "${local.environment_base_url}/keycloak/realms/${local.keycloak_realm_name}"
      : ""))
  )

  # SSO Callback URL for Temporal (derived from external URL).
  temporal_sso_callback_url = local.temporal_external_url != "" ? "${local.temporal_external_url}/auth/sso/callback" : ""
}
