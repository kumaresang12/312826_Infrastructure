# =============================================================================
# Network Module - Main (Azure)
# =============================================================================
# Standalone OpenTofu root module — Azure equivalent of aws/network
# (CloudFormation riai-vpc.yaml + cli_network_aws_deployment.yml). Creates:
#   - Resource Group
#   - Virtual Network (parallels the VPC)
#   - 4 subnets: AKS | PODS | GATEWAY | DB (DB delegated to PostgreSQL Flexible)
#   - NAT Gateway for outbound SNAT (parallels the per-AZ NAT Gateways)
#   - NSGs per subnet (parallels the control-plane Security Group)
#   - Optional VNet flow logs (parallels VPC Flow Logs)
#   - Optional Hub-Spoke VNet peering (parallels the Transit Gateway peering)
#
# Azure provides implicit internet egress + system routes, so there is no
# explicit Internet Gateway / route-table-per-AZ as in AWS — NAT Gateway is
# subnet-associated and replaces the AWS IGW+NAT+route-table plumbing.
# =============================================================================

data "azurerm_subscription" "current" {}

locals {
  subscription_id = coalesce(var.subscription_id, data.azurerm_subscription.current.subscription_id)

  resource_group_name = var.resource_group_name != "" ? var.resource_group_name : "${var.environment_name}-${var.client_id}-network-rg"
  vnet_name           = "${var.environment_name}-${var.client_id}-vnet"
  name_prefix         = "${var.environment_name}-${var.client_id}"

  # ---------------------------------------------------------------------------
  # Derived subnet CIDRs (parallels the AWS workflow's VPC_BLOCK math).
  # For a /16 VNet: AKS /18, PODS /18, GATEWAY /24, DB /24 (non-overlapping).
  # ---------------------------------------------------------------------------
  aks_subnet_cidr     = var.aks_subnet_prefix != "" ? var.aks_subnet_prefix : cidrsubnet(var.vnet_block, 2, 0)
  pods_subnet_cidr    = var.pods_subnet_prefix != "" ? var.pods_subnet_prefix : cidrsubnet(var.vnet_block, 2, 1)
  gateway_subnet_cidr = var.gateway_subnet_prefix != "" ? var.gateway_subnet_prefix : cidrsubnet(var.vnet_block, 8, 128)
  db_subnet_cidr      = var.db_subnet_prefix != "" ? var.db_subnet_prefix : cidrsubnet(var.vnet_block, 8, 129)

  # ---------------------------------------------------------------------------
  # Tags (aligned with NAMING_STANDARDS.md)
  # ---------------------------------------------------------------------------
  common_tags = merge(var.tags, {
    EnvironmentName = var.environment_name
    EnvironmentType = var.environment_type
    ClientId        = var.client_id
    Project         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
    Application     = "network"
  })
}

# =============================================================================
# Resource Group
# =============================================================================

resource "azurerm_resource_group" "network" {
  count = var.create_resource_group ? 1 : 0

  name     = local.resource_group_name
  location = var.location
  tags     = local.common_tags
}

data "azurerm_resource_group" "network" {
  count = var.create_resource_group ? 0 : 1

  name = local.resource_group_name
}

locals {
  rg_name     = var.create_resource_group ? azurerm_resource_group.network[0].name : data.azurerm_resource_group.network[0].name
  rg_location = var.create_resource_group ? azurerm_resource_group.network[0].location : data.azurerm_resource_group.network[0].location
}

# =============================================================================
# Virtual Network (parallels the VPC)
# =============================================================================

resource "azurerm_virtual_network" "main" {
  name                = local.vnet_name
  location            = local.rg_location
  resource_group_name = local.rg_name
  address_space       = [var.vnet_block]
  tags                = local.common_tags
}

# =============================================================================
# Subnets
# =============================================================================

# AKS node subnet
resource "azurerm_subnet" "aks" {
  name                 = "${local.name_prefix}-aks-snet"
  resource_group_name  = local.rg_name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = [local.aks_subnet_cidr]
}

# PODS subnet (dedicated AKS pod subnet — Azure CNI with pod_subnet_id).
# AKS stamps a Microsoft.ContainerService/managedClusters delegation + service
# association link on this subnet, so it must be declared here to avoid drift.
resource "azurerm_subnet" "pods" {
  name                 = "${local.name_prefix}-pods-snet"
  resource_group_name  = local.rg_name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = [local.pods_subnet_cidr]

  delegation {
    name = "aks-delegation"
    service_delegation {
      name    = "Microsoft.ContainerService/managedClusters"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

# GATEWAY subnet (Application Gateway / ingress — dedicated subnet)
resource "azurerm_subnet" "gateway" {
  name                 = "${local.name_prefix}-gateway-snet"
  resource_group_name  = local.rg_name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = [local.gateway_subnet_cidr]
}

# DB subnet (PostgreSQL Flexible Server — delegated, parallels the SQL subnets)
resource "azurerm_subnet" "db" {
  name                 = "${local.name_prefix}-db-snet"
  resource_group_name  = local.rg_name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = [local.db_subnet_cidr]

  service_endpoints = ["Microsoft.Storage"]

  delegation {
    name = "postgres-flexible-delegation"
    service_delegation {
      name    = "Microsoft.DBforPostgreSQL/flexibleServers"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

# =============================================================================
# Network Security Groups (parallels the control-plane Security Group)
# =============================================================================
# Created and associated per subnet so traffic rules can be tightened later.
# Default Azure NSG rules deny inbound from Internet and allow intra-VNet.

resource "azurerm_network_security_group" "aks" {
  name                = "${local.name_prefix}-aks-nsg"
  location            = local.rg_location
  resource_group_name = local.rg_name
  tags                = local.common_tags
}

resource "azurerm_network_security_group" "pods" {
  name                = "${local.name_prefix}-pods-nsg"
  location            = local.rg_location
  resource_group_name = local.rg_name
  tags                = local.common_tags
}

resource "azurerm_network_security_group" "gateway" {
  name                = "${local.name_prefix}-gateway-nsg"
  location            = local.rg_location
  resource_group_name = local.rg_name
  tags                = local.common_tags

  # Application Gateway v2 requires this inbound infrastructure port range.
  security_rule {
    name                       = "AllowGatewayManager"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "65200-65535"
    source_address_prefix      = "GatewayManager"
    destination_address_prefix = "*"
  }
}

resource "azurerm_network_security_group" "db" {
  name                = "${local.name_prefix}-db-nsg"
  location            = local.rg_location
  resource_group_name = local.rg_name
  tags                = local.common_tags
}

resource "azurerm_subnet_network_security_group_association" "aks" {
  subnet_id                 = azurerm_subnet.aks.id
  network_security_group_id = azurerm_network_security_group.aks.id
}

resource "azurerm_subnet_network_security_group_association" "pods" {
  subnet_id                 = azurerm_subnet.pods.id
  network_security_group_id = azurerm_network_security_group.pods.id
}

resource "azurerm_subnet_network_security_group_association" "gateway" {
  subnet_id                 = azurerm_subnet.gateway.id
  network_security_group_id = azurerm_network_security_group.gateway.id
}

resource "azurerm_subnet_network_security_group_association" "db" {
  subnet_id                 = azurerm_subnet.db.id
  network_security_group_id = azurerm_network_security_group.db.id
}

# =============================================================================
# NAT Gateway (outbound SNAT) — parallels the AWS NAT Gateways
# =============================================================================

resource "azurerm_public_ip" "nat" {
  count = var.enable_nat_gateway ? 1 : 0

  name                = "${local.name_prefix}-ng-pip"
  location            = local.rg_location
  resource_group_name = local.rg_name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = length(var.nat_gateway_zones) > 0 ? var.nat_gateway_zones : null
  tags                = local.common_tags
}

resource "azurerm_nat_gateway" "main" {
  count = var.enable_nat_gateway ? 1 : 0

  name                = "${local.name_prefix}-ng"
  location            = local.rg_location
  resource_group_name = local.rg_name
  sku_name            = "Standard"
  tags                = local.common_tags
}

resource "azurerm_nat_gateway_public_ip_association" "main" {
  count = var.enable_nat_gateway ? 1 : 0

  nat_gateway_id       = azurerm_nat_gateway.main[0].id
  public_ip_address_id = azurerm_public_ip.nat[0].id
}

# Associate NAT Gateway with the egress-needing subnets (AKS + PODS).
resource "azurerm_subnet_nat_gateway_association" "aks" {
  count = var.enable_nat_gateway ? 1 : 0

  subnet_id      = azurerm_subnet.aks.id
  nat_gateway_id = azurerm_nat_gateway.main[0].id
}

resource "azurerm_subnet_nat_gateway_association" "pods" {
  count = var.enable_nat_gateway ? 1 : 0

  subnet_id      = azurerm_subnet.pods.id
  nat_gateway_id = azurerm_nat_gateway.main[0].id
}

# =============================================================================
# VNet Flow Logs (parallels VPC Flow Logs -> CloudWatch)
# =============================================================================

resource "azurerm_network_watcher_flow_log" "vnet" {
  count = var.enable_flow_logs ? 1 : 0

  name                 = "${local.name_prefix}-vnet-flowlog"
  network_watcher_name = var.network_watcher_name
  resource_group_name  = var.network_watcher_resource_group_name
  target_resource_id   = azurerm_virtual_network.main.id
  storage_account_id   = var.flow_logs_storage_account_id
  enabled              = true

  retention_policy {
    enabled = var.flow_logs_retention_days > 0
    days    = var.flow_logs_retention_days
  }

  dynamic "traffic_analytics" {
    for_each = var.flow_logs_traffic_analytics_workspace_id != "" ? [1] : []
    content {
      enabled               = true
      workspace_id          = var.flow_logs_traffic_analytics_workspace_guid
      workspace_region      = var.flow_logs_traffic_analytics_workspace_location
      workspace_resource_id = var.flow_logs_traffic_analytics_workspace_id
      interval_in_minutes   = 10
    }
  }

  tags = local.common_tags
}

# =============================================================================
# Hub-Spoke VNet Peering (parallels the AWS Transit Gateway peering to Hub)
# =============================================================================

resource "azurerm_virtual_network_peering" "spoke_to_hub" {
  count = var.enable_hub_peering ? 1 : 0

  name                         = "${local.name_prefix}-to-hub-peer"
  resource_group_name          = local.rg_name
  virtual_network_name         = azurerm_virtual_network.main.name
  remote_virtual_network_id    = var.hub_virtual_network_id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
  allow_gateway_transit        = false
  use_remote_gateways          = var.hub_peering_allow_gateway_transit
}

resource "azurerm_virtual_network_peering" "hub_to_spoke" {
  count = var.enable_hub_peering && var.create_hub_side_peering ? 1 : 0

  name                         = "hub-to-${local.name_prefix}-peer"
  resource_group_name          = var.hub_resource_group_name
  virtual_network_name         = var.hub_virtual_network_name
  remote_virtual_network_id    = azurerm_virtual_network.main.id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
  allow_gateway_transit        = var.hub_peering_allow_gateway_on_hub
  use_remote_gateways          = false
}
