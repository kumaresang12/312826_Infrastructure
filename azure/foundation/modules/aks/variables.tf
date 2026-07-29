# =============================================================================
# Foundation / AKS submodule - Variables
# =============================================================================

variable "cluster_name" {
  type        = string
  description = "AKS cluster name."
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "dns_prefix" {
  type        = string
  description = "DNS prefix for the AKS API server."
}

variable "kubernetes_version" {
  type    = string
  default = ""
}

variable "sku_tier" {
  type    = string
  default = "Standard"
}

variable "automatic_channel_upgrade" {
  type    = string
  default = "patch"
}

variable "private_cluster_enabled" {
  type    = bool
  default = false
}

variable "api_server_authorized_ip_ranges" {
  type    = list(string)
  default = []
}

variable "local_account_disabled" {
  type    = bool
  default = false
}

# Networking
variable "node_subnet_id" {
  type        = string
  description = "Subnet for node VMs (AKS subnet)."
}

variable "pod_subnet_id" {
  type        = string
  description = "Subnet for pod IPs (Azure CNI dynamic allocation)."
}

variable "network_policy" {
  type    = string
  default = "calico"
}

variable "service_cidr" {
  type = string
}

variable "dns_service_ip" {
  type = string
}

# Default node pool
variable "node_pool_vm_size" {
  type = string
}

variable "node_pool_node_count" {
  type = number
}

variable "node_pool_enable_auto_scaling" {
  type = bool
}

variable "node_pool_min_count" {
  type = number
}

variable "node_pool_max_count" {
  type = number
}

variable "node_pool_os_disk_size_gb" {
  type = number
}

variable "node_pool_zones" {
  type = list(string)
}

variable "node_pool_labels" {
  type    = map(string)
  default = {}
}

# Add-on toggles
variable "enable_workload_identity" {
  type    = bool
  default = true
}

variable "enable_container_insights" {
  type    = bool
  default = true
}

variable "log_analytics_workspace_id" {
  type    = string
  default = ""
}

variable "enable_key_vault_secrets_provider" {
  type    = bool
  default = true
}

variable "enable_azure_policy" {
  type    = bool
  default = true
}

variable "enable_application_gateway" {
  type        = bool
  default     = false
  description = "Enable the AGIC (ingress_application_gateway) add-on."
}

variable "application_gateway_id" {
  type        = string
  default     = ""
  description = "Resource ID of the BYO Application Gateway for AGIC."
}

variable "tags" {
  type    = map(string)
  default = {}
}
