# =============================================================================
# Foundation Module - Input Variables (Azure)
# =============================================================================

# -----------------------------------------------------------------------------
# Environment & identity
# -----------------------------------------------------------------------------
variable "subscription_id" {
  description = "Azure subscription ID to deploy into. Empty = use the ambient subscription (az login / OIDC)."
  type        = string
  default     = ""
}

variable "location" {
  description = "Azure region (e.g. eastus). Parallels AWS aws_region."
  type        = string
}

variable "environment_name" {
  description = "Environment name, used in resource names + handover prefix (e.g. devops03, prod01)."
  type        = string

  validation {
    condition     = length(var.environment_name) > 0
    error_message = "environment_name must not be empty."
  }
}

variable "environment_type" {
  description = "Account/environment classification."
  type        = string
  default     = "sandbox"

  validation {
    condition     = contains(["production", "staging", "engineering", "sandbox"], var.environment_type)
    error_message = "environment_type must be one of: production, staging, engineering, sandbox."
  }
}

variable "client_id" {
  description = "Short client identifier used in names + handover prefix (e.g. riai)."
  type        = string
  default     = "riai"
}

variable "product" {
  description = "Product/vertical tag (Project)."
  type        = string
  default     = "common"
}

variable "owner" {
  description = "Owning team tag."
  type        = string
  default     = "SRE"
}

variable "managed_by" {
  description = "ManagedBy tag."
  type        = string
  default     = "SRE IAC DevOps"
}

# -----------------------------------------------------------------------------
# Resource group
# -----------------------------------------------------------------------------
variable "resource_group_name" {
  description = "Resource group for foundation resources. Empty = derive '<env>-<client>-foundation-rg'."
  type        = string
  default     = ""
}

variable "create_resource_group" {
  description = "Create the resource group (true) or use an existing one (false)."
  type        = bool
  default     = true
}

# -----------------------------------------------------------------------------
# Network handover (from azure/network via Key Vault)
# -----------------------------------------------------------------------------
variable "key_vault_name" {
  description = "Handover Key Vault name (see azure/parameter-store). Used for both reading network inputs and publishing foundation outputs."
  type        = string
}

variable "key_vault_resource_group_name" {
  description = "Resource group of the handover Key Vault."
  type        = string
}

variable "read_network_from_key_vault" {
  description = "Read VNet/subnet IDs from the handover Key Vault (true). If false, supply them explicitly via the *_subnet_id_override variables."
  type        = bool
  default     = true
}

variable "vnet_id_override" {
  description = "Explicit VNet ID (used when read_network_from_key_vault = false)."
  type        = string
  default     = ""
}

variable "aks_subnet_id_override" {
  description = "Explicit AKS node subnet ID (used when read_network_from_key_vault = false)."
  type        = string
  default     = ""
}

variable "pods_subnet_id_override" {
  description = "Explicit PODS subnet ID for Azure CNI dynamic allocation (used when read_network_from_key_vault = false)."
  type        = string
  default     = ""
}

variable "gateway_subnet_id_override" {
  description = "Explicit GATEWAY subnet ID for the Application Gateway (used when read_network_from_key_vault = false)."
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# AKS cluster
# -----------------------------------------------------------------------------
variable "kubernetes_version" {
  description = "AKS Kubernetes version (e.g. 1.30). Empty = AKS default for the region."
  type        = string
  default     = ""
}

variable "sku_tier" {
  description = "AKS control-plane SKU tier: Free, Standard (SLA), or Premium."
  type        = string
  default     = "Standard"

  validation {
    condition     = contains(["Free", "Standard", "Premium"], var.sku_tier)
    error_message = "sku_tier must be one of: Free, Standard, Premium."
  }
}

variable "private_cluster_enabled" {
  description = "Make the API server private (no public endpoint). Recommended for production (use a VNet-resident runner)."
  type        = bool
  default     = false
}

variable "api_server_authorized_ip_ranges" {
  description = "CIDRs allowed to reach the public API server. Parallels EKS public_access_cidrs. Empty = no restriction (only when private_cluster_enabled = false)."
  type        = list(string)
  default     = []
}

variable "local_account_disabled" {
  description = "Disable AKS local admin accounts (force Entra ID auth). Recommended true for production."
  type        = bool
  default     = false
}

variable "automatic_channel_upgrade" {
  description = "AKS auto-upgrade channel: none, patch, stable, rapid, node-image."
  type        = string
  default     = "patch"
}

# Default (system+workload) node pool — parallels the single AWS managed node group.
variable "node_pool_vm_size" {
  description = "VM size for the default node pool. Parallels eks_instance_types (e.g. AWS r6i.2xlarge ~ Azure Standard_E8s_v5)."
  type        = string
  default     = "Standard_D8s_v5"
}

variable "node_pool_node_count" {
  description = "Initial node count for the default node pool (when autoscaling disabled this is fixed)."
  type        = number
  default     = 2
}

variable "node_pool_enable_auto_scaling" {
  description = "Enable cluster autoscaler on the default node pool."
  type        = bool
  default     = true
}

variable "node_pool_min_count" {
  description = "Minimum nodes when autoscaling. Parallels eks_min_size."
  type        = number
  default     = 2
}

variable "node_pool_max_count" {
  description = "Maximum nodes when autoscaling. Parallels eks_max_size."
  type        = number
  default     = 4
}

variable "node_pool_os_disk_size_gb" {
  description = "OS disk size (GiB) per node. Parallels eks_disk_size."
  type        = number
  default     = 50
}

variable "node_pool_zones" {
  description = "Availability zones for the default node pool."
  type        = list(string)
  default     = ["1", "2", "3"]
}

variable "node_pool_labels" {
  description = "Kubernetes labels applied to default node pool nodes. Parallels eks_kubernetes_labels (nodeclass=...)."
  type        = map(string)
  default     = {}
}

variable "network_policy" {
  description = "AKS network policy engine: azure, calico, or cilium. Empty = none."
  type        = string
  default     = "calico"
}

variable "service_cidr" {
  description = "Kubernetes service CIDR (must not overlap the VNet)."
  type        = string
  default     = "172.16.0.0/16"
}

variable "dns_service_ip" {
  description = "Cluster DNS service IP (must be within service_cidr)."
  type        = string
  default     = "172.16.0.10"
}

# -----------------------------------------------------------------------------
# AKS native add-ons (toggles)
# -----------------------------------------------------------------------------
variable "enable_container_insights" {
  description = "Enable the OMS agent (Container Insights). Parallels CloudWatch Observability addon."
  type        = bool
  default     = true
}

variable "log_analytics_workspace_id" {
  description = "Existing Log Analytics workspace ID for Container Insights. Empty + enable_container_insights = create one."
  type        = string
  default     = ""
}

variable "log_analytics_retention_days" {
  description = "Retention (days) for a created Log Analytics workspace."
  type        = number
  default     = 30
}

variable "enable_key_vault_secrets_provider" {
  description = "Enable the Key Vault Secrets Provider CSI add-on (secret rotation)."
  type        = bool
  default     = true
}

variable "enable_azure_policy" {
  description = "Enable the Azure Policy add-on for AKS."
  type        = bool
  default     = true
}

variable "enable_workload_identity" {
  description = "Enable OIDC issuer + Workload Identity. Parallels EKS OIDC provider + IRSA."
  type        = bool
  default     = true
}

variable "enable_acr_pull" {
  description = "Grant the kubelet identity AcrPull on acr_id (if provided)."
  type        = bool
  default     = false
}

variable "acr_id" {
  description = "Azure Container Registry resource ID to grant AcrPull to the kubelet identity."
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# Application Gateway (BYO, wired to AGIC) — parallels ALB
# -----------------------------------------------------------------------------
variable "enable_application_gateway" {
  description = "Create the Application Gateway and enable the AGIC add-on. Parallels alb_enable + AWS LB Controller."
  type        = bool
  default     = true
}

variable "app_gateway_sku" {
  description = "Application Gateway SKU: Standard_v2 or WAF_v2."
  type        = string
  default     = "Standard_v2"

  validation {
    condition     = contains(["Standard_v2", "WAF_v2"], var.app_gateway_sku)
    error_message = "app_gateway_sku must be Standard_v2 or WAF_v2."
  }
}

variable "app_gateway_min_capacity" {
  description = "Application Gateway autoscale minimum capacity units."
  type        = number
  default     = 2
}

variable "app_gateway_max_capacity" {
  description = "Application Gateway autoscale maximum capacity units."
  type        = number
  default     = 10
}

variable "app_gateway_zones" {
  description = "Availability zones for the Application Gateway + its public IP."
  type        = list(string)
  default     = ["1", "2", "3"]
}

variable "app_gateway_enable_waf" {
  description = "Enable WAF policy (requires app_gateway_sku = WAF_v2). Parallels alb_enable_waf."
  type        = bool
  default     = false
}

variable "app_gateway_waf_mode" {
  description = "WAF mode: Detection (monitoring) or Prevention. AWS defaulted to monitoring."
  type        = string
  default     = "Detection"

  validation {
    condition     = contains(["Detection", "Prevention"], var.app_gateway_waf_mode)
    error_message = "app_gateway_waf_mode must be Detection or Prevention."
  }
}

variable "app_gateway_rewrite_rule_set_name" {
  description = "Name of the App Gateway rewrite rule set that injects security response headers (HSTS). Ingresses reference it via appgw.ingress.kubernetes.io/rewrite-rule-set (keep in sync with keycloak/temporal appgw_rewrite_rule_set_name)."
  type        = string
  default     = "security-response-headers"
}

variable "app_gateway_hsts_header_value" {
  description = "Value for the Strict-Transport-Security (HSTS) response header. max-age must be >= 31536000 to satisfy the Accenture Application Security Standard."
  type        = string
  default     = "max-age=31536000; includeSubDomains"

  validation {
    condition     = can(regex("max-age=[0-9]+", var.app_gateway_hsts_header_value)) && tonumber(regex("max-age=([0-9]+)", var.app_gateway_hsts_header_value)[0]) >= 31536000
    error_message = "app_gateway_hsts_header_value must include max-age with a value >= 31536000."
  }
}

variable "app_gateway_enable_backend_https" {
  description = "Enable backend end-to-end TLS (azure-362): generate a self-signed backend cert, install it as a Trusted Root Certificate on the gateway, and publish it to Key Vault for the platform TLS backends. All-or-nothing across app backends: only enable once Keycloak AND Temporal serve TLS, otherwise AGIC is denied and both ingresses break."
  type        = bool
  default     = false
}

variable "app_gateway_backend_trusted_root_cert_name" {
  description = "Name of the Trusted Root Certificate installed on the gateway for backend E2E TLS. Ingresses reference it via appgw.ingress.kubernetes.io/appgw-trusted-root-certificate (keep in sync with keycloak/temporal appgw_backend_trusted_root_cert_name)."
  type        = string
  default     = "backend-e2e-tls"
}

variable "app_gateway_backend_cert_common_name" {
  description = "CN/SAN of the self-signed backend certificate. Ingresses reference it via appgw.ingress.kubernetes.io/backend-hostname (keep in sync with keycloak/temporal appgw_backend_hostname)."
  type        = string
  default     = "backend.internal"
}

# -----------------------------------------------------------------------------
# Azure Files (Storage Account + File Share) — parallels EFS
# -----------------------------------------------------------------------------
variable "enable_file_share" {
  description = "Create the Storage Account + File Share. Parallels efs_enable."
  type        = bool
  default     = true
}

variable "file_share_protocol" {
  description = "File share protocol: SMB (Standard, broadly compatible) or NFS (Premium, POSIX, closest to EFS)."
  type        = string
  default     = "SMB"

  validation {
    condition     = contains(["SMB", "NFS"], var.file_share_protocol)
    error_message = "file_share_protocol must be SMB or NFS."
  }
}

variable "file_share_quota_gb" {
  description = "File share quota in GiB."
  type        = number
  default     = 100
}

variable "file_share_replication" {
  description = "Storage account replication: LRS, ZRS, GRS. (NFS/Premium supports LRS/ZRS only.)"
  type        = string
  default     = "LRS"
}

variable "file_share_allowed_subnet_ids" {
  description = "If non-empty, restrict the storage account to these subnet IDs (Deny default). Requires Microsoft.Storage service endpoint on those subnets. NFS REQUIRES this to be set."
  type        = list(string)
  default     = []
}

# -----------------------------------------------------------------------------
# Sample Workload Identity (optional demonstration)
# -----------------------------------------------------------------------------
variable "create_sample_workload_identity" {
  description = "Create a sample User-Assigned Managed Identity + federated credential bound to a K8s ServiceAccount (demonstration of Workload Identity)."
  type        = bool
  default     = false
}

variable "sample_workload_identity_namespace" {
  description = "K8s namespace for the sample workload identity ServiceAccount."
  type        = string
  default     = "default"
}

variable "sample_workload_identity_service_account" {
  description = "K8s ServiceAccount name for the sample workload identity."
  type        = string
  default     = "workload-identity-sa"
}

# -----------------------------------------------------------------------------
# Handover
# -----------------------------------------------------------------------------
variable "publish_handover_outputs" {
  description = "Write foundation outputs (cluster name, OIDC issuer, app gateway, file share, ...) to the handover Key Vault."
  type        = bool
  default     = true
}

# -----------------------------------------------------------------------------
# Tags
# -----------------------------------------------------------------------------
variable "tags" {
  description = "Extra tags merged into the standard tag set."
  type        = map(string)
  default     = {}
}
