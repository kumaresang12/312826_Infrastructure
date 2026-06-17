# =============================================================================
# Network Module - Outputs (Azure)
# =============================================================================
# Mirrors the AWS network stack outputs (VpcId, SubnetIds, route tables...).
# These are also published to the Key Vault handover store (kv-outputs.tf) for
# loose-coupled consumption by downstream modules.
# =============================================================================

output "resource_group_name" {
  description = "Network Resource Group name."
  value       = local.rg_name
}

output "location" {
  description = "Azure region of the network."
  value       = local.rg_location
}

output "subscription_id" {
  description = "Subscription that hosts the network."
  value       = local.subscription_id
}

# -----------------------------------------------------------------------------
# Virtual Network (parallels VpcId / VPCID)
# -----------------------------------------------------------------------------

output "vnet_id" {
  description = "Virtual Network resource ID (parallels VpcId)."
  value       = azurerm_virtual_network.main.id
}

output "vnet_name" {
  description = "Virtual Network name."
  value       = azurerm_virtual_network.main.name
}

output "vnet_cidr" {
  description = "Virtual Network address space."
  value       = var.vnet_block
}

# -----------------------------------------------------------------------------
# Subnets (parallels PublicSubnet*/PrivateSubnet* + SubnetIds)
# -----------------------------------------------------------------------------

output "aks_subnet_id" {
  description = "AKS node subnet ID."
  value       = azurerm_subnet.aks.id
}

output "pods_subnet_id" {
  description = "PODS subnet ID (Azure CNI dynamic pod allocation)."
  value       = azurerm_subnet.pods.id
}

output "gateway_subnet_id" {
  description = "GATEWAY subnet ID (Application Gateway / ingress)."
  value       = azurerm_subnet.gateway.id
}

output "db_subnet_id" {
  description = "DB subnet ID (PostgreSQL Flexible Server, delegated)."
  value       = azurerm_subnet.db.id
}

output "subnet_ids" {
  description = "Map of all subnet IDs by role (parallels the AWS SubnetIds join)."
  value = {
    aks     = azurerm_subnet.aks.id
    pods    = azurerm_subnet.pods.id
    gateway = azurerm_subnet.gateway.id
    db      = azurerm_subnet.db.id
  }
}

output "subnet_cidrs" {
  description = "Map of the resolved subnet CIDRs by role."
  value = {
    aks     = local.aks_subnet_cidr
    pods    = local.pods_subnet_cidr
    gateway = local.gateway_subnet_cidr
    db      = local.db_subnet_cidr
  }
}

# -----------------------------------------------------------------------------
# NAT Gateway
# -----------------------------------------------------------------------------

output "nat_gateway_id" {
  description = "NAT Gateway resource ID (null when disabled)."
  value       = var.enable_nat_gateway ? azurerm_nat_gateway.main[0].id : null
}

output "nat_public_ip" {
  description = "NAT Gateway public (egress) IP address (null when disabled)."
  value       = var.enable_nat_gateway ? azurerm_public_ip.nat[0].ip_address : null
}

# -----------------------------------------------------------------------------
# NSGs
# -----------------------------------------------------------------------------

output "nsg_ids" {
  description = "Map of NSG IDs by subnet role."
  value = {
    aks     = azurerm_network_security_group.aks.id
    pods    = azurerm_network_security_group.pods.id
    gateway = azurerm_network_security_group.gateway.id
    db      = azurerm_network_security_group.db.id
  }
}

# -----------------------------------------------------------------------------
# Hub peering
# -----------------------------------------------------------------------------

output "hub_peering_id" {
  description = "Spoke->Hub VNet peering ID (null when hub peering disabled)."
  value       = var.enable_hub_peering ? azurerm_virtual_network_peering.spoke_to_hub[0].id : null
}

# -----------------------------------------------------------------------------
# Next steps
# -----------------------------------------------------------------------------

output "next_steps" {
  description = "Wiring guidance for downstream modules."
  value       = <<-EOT

    ============================================================================
    Azure Network Ready!
    ============================================================================

    Environment:      ${var.environment_name}
    Resource Group:   ${local.rg_name}
    VNet:             ${azurerm_virtual_network.main.name} (${var.vnet_block})
    Subnets:
      AKS:            ${local.aks_subnet_cidr}
      PODS:           ${local.pods_subnet_cidr}
      GATEWAY:        ${local.gateway_subnet_cidr}
      DB:             ${local.db_subnet_cidr}
    NAT Gateway:      ${var.enable_nat_gateway ? "enabled" : "disabled"}
    Hub peering:      ${var.enable_hub_peering ? "enabled" : "disabled"}
    Handover (KV):    ${var.publish_handover_outputs ? var.key_vault_name : "not published"}

    Downstream modules read these values from the Key Vault handover store
    under secret names like:
      ${var.environment_name}-${var.client_id}-network-vnet-id
      ${var.environment_name}-${var.client_id}-network-aks-subnet-id
      ${var.environment_name}-${var.client_id}-network-db-subnet-id

    ============================================================================
  EOT
}
