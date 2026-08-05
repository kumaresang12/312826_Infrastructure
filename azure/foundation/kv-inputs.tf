# =============================================================================
# Foundation Module - Handover Inputs from Key Vault (Azure)
# =============================================================================
# Replaces the AWS foundation handover reads (ssm-inputs.tf, which read
# /${env}/riai/network/* via data "aws_ssm_parameter"). Reads the VNet/subnet
# IDs that azure/network published to the shared Key Vault.
#
# Secret names follow the step-3 convention:
#   ${environment_name}-${client_id}-network-<key>
# e.g. devops03-riai-network-aks-subnet-id
# =============================================================================

locals {
  kv_input_prefix = "${var.environment_name}-${var.client_id}-network"

  network_input_keys = var.read_network_from_key_vault ? {
    vnet_id        = "${local.kv_input_prefix}-vnet-id"
    aks_subnet     = "${local.kv_input_prefix}-aks-subnet-id"
    pods_subnet    = "${local.kv_input_prefix}-pods-subnet-id"
    gateway_subnet = "${local.kv_input_prefix}-gateway-subnet-id"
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
  # Resolved network inputs: from Key Vault when enabled, else from overrides.
  resolved_vnet_id = var.read_network_from_key_vault ? (
    data.azurerm_key_vault_secret.network["vnet_id"].value
  ) : var.vnet_id_override

  resolved_aks_subnet_id = var.read_network_from_key_vault ? (
    data.azurerm_key_vault_secret.network["aks_subnet"].value
  ) : var.aks_subnet_id_override

  resolved_pods_subnet_id = var.read_network_from_key_vault ? (
    data.azurerm_key_vault_secret.network["pods_subnet"].value
  ) : var.pods_subnet_id_override

  resolved_gateway_subnet_id = var.read_network_from_key_vault ? (
    data.azurerm_key_vault_secret.network["gateway_subnet"].value
  ) : var.gateway_subnet_id_override
}
