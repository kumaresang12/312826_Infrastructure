# =============================================================================
# Network Module - Handover Outputs to Key Vault (Azure)
# =============================================================================
# Replaces the AWS network handover (SSM ssm-outputs.tf). Network is an
# upstream module: it publishes VNet/subnet IDs to the shared Key Vault so
# downstream modules (foundation, aurora, ...) can read them via kv-inputs.
#
# Convention (see azure/parameter-store/README.md): one Key Vault per
# subscription/account_type; environment encoded in the secret-name prefix;
# the AWS SSM path "/${env}/riai/network/<key>" is flattened to the valid
# Key Vault secret name "${env}-${client}-network-<key>" (/ and _ -> -).
# =============================================================================

data "azurerm_key_vault" "handover" {
  count = var.publish_handover_outputs ? 1 : 0

  name                = var.key_vault_name
  resource_group_name = var.key_vault_resource_group_name
}

locals {
  kv_prefix = "${var.environment_name}-${var.client_id}"

  # Logical "<category>/<key>" -> value. Mirrors the keys the AWS modules read
  # from SSM (network/vpc_id, network/eks_subnet_ids, ...).
  handover_values = {
    "network/vnet_id"             = azurerm_virtual_network.main.id
    "network/vnet_name"           = azurerm_virtual_network.main.name
    "network/vnet_cidr"           = var.vnet_block
    "network/resource_group"      = local.rg_name
    "network/location"            = local.rg_location
    "network/aks_subnet_id"       = azurerm_subnet.aks.id
    "network/pods_subnet_id"      = azurerm_subnet.pods.id
    "network/gateway_subnet_id"   = azurerm_subnet.gateway.id
    "network/db_subnet_id"        = azurerm_subnet.db.id
    "network/aks_subnet_cidr"     = local.aks_subnet_cidr
    "network/pods_subnet_cidr"    = local.pods_subnet_cidr
    "network/gateway_subnet_cidr" = local.gateway_subnet_cidr
    "network/db_subnet_cidr"      = local.db_subnet_cidr
    # Comma-separated lists mirror the AWS "*_subnet_ids" SSM values that
    # downstream modules split on ",".
    "network/private_subnet_ids" = join(",", [azurerm_subnet.aks.id, azurerm_subnet.pods.id, azurerm_subnet.db.id])
  }

  # Flatten to valid Key Vault secret names.
  handover_secret_names = var.publish_handover_outputs ? {
    for path, value in local.handover_values :
    path => replace(replace("${local.kv_prefix}-${path}", "/", "-"), "_", "-")
  } : {}
}

resource "azurerm_key_vault_secret" "handover" {
  for_each = local.handover_secret_names

  key_vault_id = data.azurerm_key_vault.handover[0].id
  name         = each.value
  value        = local.handover_values[each.key]
  content_type = "text/plain"
  tags         = local.common_tags
}
