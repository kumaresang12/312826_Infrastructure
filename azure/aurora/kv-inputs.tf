# =============================================================================
# Aurora Module - Handover Inputs from Key Vault (Azure)
# =============================================================================
# Replaces the AWS aurora handover reads (ssm-inputs.tf, which read
# /${env}/riai/network/vpc_id, vpc_cidr, sql_subnet_ids). Reads the VNet ID
# (for the private DNS zone link) and the delegated DB subnet ID that
# azure/network published to the shared Key Vault.
#
# Secret names follow the step-3 convention:
#   ${environment_name}-${client_id}-network-<key>
# e.g. devops18-riai-network-db-subnet-id
# =============================================================================

locals {
  kv_input_prefix = "${var.environment_name}-${var.client_id}-network"

  network_input_keys = var.read_network_from_key_vault ? {
    vnet_id   = "${local.kv_input_prefix}-vnet-id"
    db_subnet = "${local.kv_input_prefix}-db-subnet-id"
  } : {}
}

data "azurerm_key_vault" "handover" {
  name                = var.key_vault_name
  resource_group_name = var.key_vault_resource_group_name
}

data "azurerm_key_vault_secret" "network" {
  for_each = local.network_input_keys

  name         = each.value
  key_vault_id = data.azurerm_key_vault.handover.id
}

locals {
  resolved_vnet_id = var.read_network_from_key_vault ? (
    data.azurerm_key_vault_secret.network["vnet_id"].value
  ) : var.vnet_id_override

  resolved_db_subnet_id = var.read_network_from_key_vault ? (
    data.azurerm_key_vault_secret.network["db_subnet"].value
  ) : var.db_subnet_id_override
}
