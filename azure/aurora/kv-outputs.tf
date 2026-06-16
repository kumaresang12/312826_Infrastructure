# =============================================================================
# Aurora Module - Handover Outputs to Key Vault (Azure)
# =============================================================================
# Replaces the AWS aurora handover (ssm-outputs.tf, /${env}/riai/aurora/*).
# Aurora is an upstream module for the platform components (keycloak, temporal,
# milvus, ...): it publishes the connection coordinates + credentials to the
# shared Key Vault.
#
# Secret-name convention (see azure/parameter-store/README.md):
#   ${environment_name}-${client_id}-<category>-<key>
# AWS category "aurora" maps to Azure "postgres".
# =============================================================================

locals {
  kv_output_prefix = "${var.environment_name}-${var.client_id}"

  # Non-secret connection coordinates (parallels /${env}/riai/aurora/*).
  handover_values = {
    "postgres/host"                = azurerm_postgresql_flexible_server.main.fqdn
    "postgres/server_name"         = azurerm_postgresql_flexible_server.main.name
    "postgres/server_id"           = azurerm_postgresql_flexible_server.main.id
    "postgres/port"                = "5432"
    "postgres/database_name"       = var.database_name
    "postgres/administrator_login" = var.administrator_login
    "postgres/version"             = var.postgresql_version
    "postgres/resource_group"      = local.rg_name
    # Comma-separated read replica FQDNs (parallels reader_endpoint).
    "postgres/replica_hosts" = join(",", [for r in azurerm_postgresql_flexible_server.replica : r.fqdn])
  }

  handover_secret_names = var.publish_handover_outputs ? {
    for path, value in local.handover_values :
    path => replace(replace("${local.kv_output_prefix}-${path}", "/", "-"), "_", "-")
  } : {}
}

resource "azurerm_key_vault_secret" "handover" {
  for_each = local.handover_secret_names

  key_vault_id = data.azurerm_key_vault.handover.id
  name         = each.value
  value        = local.handover_values[each.key]
  content_type = "text/plain"
  tags         = local.common_tags
}

# Admin password as a dedicated secret (parallels the SecureString
# /${env}/riai/aurora/master_password). Key Vault secrets are always encrypted.
resource "azurerm_key_vault_secret" "administrator_password" {
  count = var.publish_handover_outputs ? 1 : 0

  key_vault_id = data.azurerm_key_vault.handover.id
  name         = "${local.kv_output_prefix}-postgres-administrator-password"
  value        = var.administrator_password
  content_type = "password"
  tags         = local.common_tags
}
