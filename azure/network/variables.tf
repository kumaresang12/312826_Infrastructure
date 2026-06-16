# =============================================================================
# Network Module - Variables (Azure)
# =============================================================================
# Azure equivalent of the AWS network CloudFormation stack + its deployment
# workflow (cli_network_aws_deployment.yml). Mirrors the same environment
# variables (VPC_BLOCK -> vnet_block, AWS_REGION -> location, etc.) and the
# CIDR-derivation logic, but with an Azure-idiomatic 4-subnet layout:
#   AKS nodes | PODS | GATEWAY (App Gateway) | DB (PostgreSQL Flexible Server)
# =============================================================================

# =============================================================================
# Subscription / Environment
# =============================================================================

variable "subscription_id" {
  description = "Azure Subscription ID where the network is created (defaults to the provider subscription if empty)."
  type        = string
  default     = ""
}

variable "location" {
  description = "Azure region for all network resources (parallels AWS_REGION). Example: 'westeurope'."
  type        = string
}

variable "environment_name" {
  description = "Logical environment name (parallels the GitHub environment, e.g. 'devops03', 'prod01'). Used for naming and the handover secret prefix."
  type        = string

  validation {
    condition     = length(var.environment_name) > 0
    error_message = "environment_name is required."
  }
}

variable "environment_type" {
  description = "Environment type tag (sandbox, development, test, production)."
  type        = string
  default     = "sandbox"
}

variable "client_id" {
  description = "Short client/product identifier used in resource names (parallels CLIENT_ID, e.g. 'riai'). Keep it short."
  type        = string
  default     = "riai"
}

# =============================================================================
# Tag metadata (parallels NAMING_STANDARDS.md)
# =============================================================================

variable "product" {
  description = "Product tag value (parallels PRODUCT)."
  type        = string
  default     = "riai"
}

variable "owner" {
  description = "Owner tag value (parallels OWNER)."
  type        = string
  default     = "RI.AI SRE Devops Team"
}

variable "managed_by" {
  description = "ManagedBy tag value (parallels MANAGED_BY)."
  type        = string
  default     = "SRE IAC DevOps"
}

# =============================================================================
# Naming overrides
# =============================================================================

variable "resource_group_name" {
  description = "Name of the network Resource Group. Defaults to '<environment>-<client_id>-network-rg' when empty."
  type        = string
  default     = ""
}

variable "create_resource_group" {
  description = "Whether to create the network Resource Group. Set false to use a pre-existing one referenced by resource_group_name."
  type        = bool
  default     = true
}

# =============================================================================
# Address space
# =============================================================================
# Parallels VPC_BLOCK. The AWS workflow required a /16; this module keeps that
# convention but derives an Azure-idiomatic 4-subnet layout. Each subnet CIDR
# can be overridden explicitly; when left empty it is derived from vnet_block.

variable "vnet_block" {
  description = <<-EOT
    CIDR for the VNet (parallels VPC_BLOCK). A /16 is recommended so the
    derived subnet layout fits:
      AKS     /18  (cidrsubnet(vnet, 2, 0))   e.g. x.0.0/18
      PODS    /18  (cidrsubnet(vnet, 2, 1))   e.g. x.64.0/18
      GATEWAY /24  (cidrsubnet(vnet, 8, 128)) e.g. x.128.0/24
      DB      /24  (cidrsubnet(vnet, 8, 129)) e.g. x.129.0/24
  EOT
  type        = string

  validation {
    condition     = can(cidrhost(var.vnet_block, 0))
    error_message = "vnet_block must be a valid CIDR (e.g. 10.112.0.0/16)."
  }
}

variable "aks_subnet_prefix" {
  description = "Explicit CIDR for the AKS node subnet. Empty = derive cidrsubnet(vnet_block, 2, 0) (a /18 for a /16 VNet)."
  type        = string
  default     = ""
}

variable "pods_subnet_prefix" {
  description = "Explicit CIDR for the PODS subnet (Azure CNI dynamic pod allocation). Empty = derive cidrsubnet(vnet_block, 2, 1)."
  type        = string
  default     = ""
}

variable "gateway_subnet_prefix" {
  description = "Explicit CIDR for the GATEWAY subnet (Application Gateway / ingress). Empty = derive cidrsubnet(vnet_block, 8, 128) (a /24)."
  type        = string
  default     = ""
}

variable "db_subnet_prefix" {
  description = "Explicit CIDR for the DB subnet (PostgreSQL Flexible Server, delegated). Empty = derive cidrsubnet(vnet_block, 8, 129) (a /24)."
  type        = string
  default     = ""
}

# =============================================================================
# NAT Gateway (outbound) — parallels the AWS NAT Gateways
# =============================================================================

variable "enable_nat_gateway" {
  description = "Create an Azure NAT Gateway for deterministic outbound SNAT on the AKS and PODS subnets (parallels the AWS per-AZ NAT Gateways)."
  type        = bool
  default     = true
}

variable "nat_gateway_zones" {
  description = "Optional availability zones for the NAT Gateway public IP (e.g. [\"1\"]). Empty = regional (no zone)."
  type        = list(string)
  default     = []
}

# =============================================================================
# VNet Flow Logs — parallels the AWS VPC Flow Logs
# =============================================================================

variable "enable_flow_logs" {
  description = "Enable VNet flow logs via Network Watcher (parallels AWS VPC Flow Logs). Requires flow_logs_storage_account_id."
  type        = bool
  default     = false
}

variable "network_watcher_name" {
  description = "Name of the existing Network Watcher to host the flow log (e.g. 'NetworkWatcher_westeurope')."
  type        = string
  default     = ""
}

variable "network_watcher_resource_group_name" {
  description = "Resource Group of the Network Watcher (typically 'NetworkWatcherRG')."
  type        = string
  default     = "NetworkWatcherRG"
}

variable "flow_logs_storage_account_id" {
  description = "Storage Account resource ID that receives VNet flow logs (required when enable_flow_logs = true)."
  type        = string
  default     = ""
}

variable "flow_logs_retention_days" {
  description = "Retention (days) for VNet flow logs (parallels VPCFlowLogRetention; AWS allowed 14-730)."
  type        = number
  default     = 14

  validation {
    condition     = var.flow_logs_retention_days >= 0 && var.flow_logs_retention_days <= 730
    error_message = "flow_logs_retention_days must be between 0 and 730."
  }
}

variable "flow_logs_traffic_analytics_workspace_id" {
  description = "Optional Log Analytics Workspace resource ID to enable Traffic Analytics on the flow log."
  type        = string
  default     = ""
}

variable "flow_logs_traffic_analytics_workspace_guid" {
  description = "Workspace GUID (customerId) of the Log Analytics Workspace, required when enabling Traffic Analytics."
  type        = string
  default     = ""
}

variable "flow_logs_traffic_analytics_workspace_location" {
  description = "Location of the Log Analytics Workspace, required when enabling Traffic Analytics."
  type        = string
  default     = ""
}

# =============================================================================
# Hub-Spoke connectivity — parallels the AWS Transit Gateway + Hub peering
# =============================================================================
# Azure equivalent of the Transit Gateway attachment + Hub peering done in the
# AWS network workflow. Implemented as VNet peering. Off by default until the
# hub is confirmed (open question #5 in the migration analysis).

variable "enable_hub_peering" {
  description = "Create a VNet peering from this spoke VNet to a hub VNet (parallels the AWS Transit Gateway peering to the Hub account)."
  type        = bool
  default     = false
}

variable "hub_virtual_network_id" {
  description = "Resource ID of the hub VNet to peer with (required when enable_hub_peering = true)."
  type        = string
  default     = ""
}

variable "hub_peering_allow_gateway_transit" {
  description = "Allow this spoke to use the hub's VPN/ExpressRoute gateway (use_remote_gateways on the spoke side)."
  type        = bool
  default     = false
}

variable "create_hub_side_peering" {
  description = <<-EOT
    Also create the reverse (hub -> spoke) peering. Requires that the hub VNet
    lives in the SAME subscription/tenant and that the deploying identity has
    Network Contributor on the hub VNet's resource group. Provide
    hub_virtual_network_name and hub_resource_group_name when true.
  EOT
  type        = bool
  default     = false
}

variable "hub_virtual_network_name" {
  description = "Name of the hub VNet (required when create_hub_side_peering = true)."
  type        = string
  default     = ""
}

variable "hub_resource_group_name" {
  description = "Resource Group of the hub VNet (required when create_hub_side_peering = true)."
  type        = string
  default     = ""
}

variable "hub_peering_allow_gateway_on_hub" {
  description = "On the hub->spoke peering, advertise the hub gateway (allow_gateway_transit on the hub side)."
  type        = bool
  default     = false
}

# =============================================================================
# Handover publish (Key Vault) — parallels writing outputs to SSM
# =============================================================================
# Network is an upstream module: it publishes VNet/subnet IDs to the shared
# Key Vault handover store (see azure/parameter-store) so downstream modules
# (foundation, aurora, ...) can read them. Replaces the AWS ssm-outputs.tf.

variable "publish_handover_outputs" {
  description = "Write VNet/subnet outputs to the shared Key Vault handover store (parallels SSM ssm-outputs.tf)."
  type        = bool
  default     = true
}

variable "key_vault_name" {
  description = "Name of the shared handover Key Vault (required when publish_handover_outputs = true). One vault per subscription/account_type."
  type        = string
  default     = ""
}

variable "key_vault_resource_group_name" {
  description = "Resource Group of the shared handover Key Vault (required when publish_handover_outputs = true)."
  type        = string
  default     = ""
}

# =============================================================================
# Tags
# =============================================================================

variable "tags" {
  description = "Additional tags merged onto the standard tag set for all resources."
  type        = map(string)
  default     = {}
}
