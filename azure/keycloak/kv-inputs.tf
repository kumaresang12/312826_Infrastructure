# =============================================================================
# Keycloak Module - Handover Inputs from Key Vault (Azure)
# =============================================================================
# Replaces the AWS keycloak ssm-inputs.tf (which read /${env}/riai/eks/*,
# /vpc/*, /alb/*, /aurora/* via data "aws_ssm_parameter"). Reads the AKS and
# PostgreSQL coordinates that azure/foundation and azure/aurora published to the
# shared Key Vault.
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

  aks_input_keys = var.read_aks_from_key_vault ? {
    cluster_name   = "${local.kv_aks_prefix}-cluster-name"
    resource_group = "${local.kv_aks_prefix}-resource-group"
  } : {}

  postgres_input_keys = var.use_postgres_kv ? {
    host          = "${local.kv_postgres_prefix}-host"
    database_name = "${local.kv_postgres_prefix}-database-name"
    admin_login   = "${local.kv_postgres_prefix}-administrator-login"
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

data "azurerm_key_vault_secret" "backend_tls" {
  for_each = local.backend_tls_input_keys

  name         = each.value
  key_vault_id = data.azurerm_key_vault.handover.id
}

# -----------------------------------------------------------------------------
# Resolved Inputs
# -----------------------------------------------------------------------------
locals {
  # AKS coordinates for the kubernetes/kubectl providers (main.tf).
  aks_cluster_name   = var.read_aks_from_key_vault ? data.azurerm_key_vault_secret.aks["cluster_name"].value : var.aks_cluster_name_override
  aks_resource_group = var.read_aks_from_key_vault ? data.azurerm_key_vault_secret.aks["resource_group"].value : var.aks_resource_group_override

  # PostgreSQL (Flexible Server) connection coordinates. The admin PASSWORD is
  # passed as a secret (TF_VAR_postgresql_password), matching the AWS module
  # (AURORA_MASTER_PASSWORD); host/database/login come from the handover vault.
  aurora_endpoint      = var.use_postgres_kv ? data.azurerm_key_vault_secret.postgres["host"].value : var.aurora_endpoint
  postgres_database    = var.use_postgres_kv ? data.azurerm_key_vault_secret.postgres["database_name"].value : "postgres"
  postgres_admin_login = var.use_postgres_kv ? data.azurerm_key_vault_secret.postgres["admin_login"].value : var.postgresql_user

  # =============================================================================
  # Dynamic URL Derivation (parallels the AWS ssm-inputs.tf locals)
  # Pattern: https://{environment_name}.{domain_name}/keycloak
  # =============================================================================
  resolved_domain_name = var.domain_name
  url_protocol         = var.enable_https ? "https" : "http"

  environment_base_url = (
    local.resolved_domain_name != ""
    ? "${local.url_protocol}://${var.environment_name}.${local.resolved_domain_name}"
    : ""
  )

  # Keycloak external URL for SSO callbacks and provider authentication.
  keycloak_external_url = local.resolved_domain_name != "" ? "${local.environment_base_url}/keycloak" : ""

  # Keycloak realm URL for OIDC configuration.
  # Must use the realm NAME (the id the realm is created with, e.g. "riai-sec"),
  # NOT client_alias — the realm segment in the URL has to match the actual realm
  # or downstream OIDC consumers (temporal, opa, ...) get "Realm does not exist".
  keycloak_realm_url = local.resolved_domain_name != "" ? "${local.keycloak_external_url}/realms/${local.keycloak_realm_name}" : ""
}
