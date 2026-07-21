# =============================================================================
# OPA Module - Variables (Azure)
# =============================================================================
# Azure-flavored mirror of aws/opa/variables.tf. AWS-specific variables
# (aws_region, eks_cluster_name, S3/IRSA, KMS) are replaced by their Azure
# equivalents (subscription, Key Vault handover, AKS access, Storage Account).
# =============================================================================

# =============================================================================
# Azure / Environment Configuration
# =============================================================================

variable "subscription_id" {
  description = "Azure subscription ID. Leave empty to use the credentials' default subscription."
  type        = string
  default     = ""
}

variable "location" {
  description = "Azure region for the OPA Storage Account (e.g. eastus2)."
  type        = string
}

variable "environment_name" {
  description = "Environment name used for handover secret names (e.g., devops03, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, staging, production)"
  type        = string
  default     = "sandbox"
}

# =============================================================================
# Handover Key Vault (azure/parameter-store)
# =============================================================================

variable "key_vault_name" {
  description = "Name of the shared handover Key Vault (e.g., riai-sandbox-kv)"
  type        = string
}

variable "key_vault_resource_group_name" {
  description = "Resource group containing the shared handover Key Vault"
  type        = string
}

variable "publish_handover_outputs" {
  description = "Publish OPA handover secrets (namespace, endpoint, bearer token) to the Key Vault"
  type        = bool
  default     = true
}

# =============================================================================
# AKS Access
# =============================================================================

variable "read_aks_from_key_vault" {
  description = "Read AKS cluster-name / resource-group from the handover Key Vault (published by azure/foundation)"
  type        = bool
  default     = true
}

variable "aks_cluster_name_override" {
  description = "AKS cluster name (used only when read_aks_from_key_vault = false)"
  type        = string
  default     = ""
}

variable "aks_resource_group_override" {
  description = "AKS resource group (used only when read_aks_from_key_vault = false)"
  type        = string
  default     = ""
}

variable "aks_use_admin_config" {
  description = "Use the AKS admin (client-cert) kubeconfig. Set false to authenticate via kubelogin (required once local accounts are disabled on the cluster)."
  type        = bool
  default     = true
}

# =============================================================================
# Object Storage (Azure Blob) — replaces AWS S3 bucket + IRSA
# =============================================================================

variable "create_storage_account" {
  description = "Create a new Storage Account + container for the OPA bundle. Set false to use an existing account (provide storage_account_name/key)."
  type        = bool
  default     = true
}

variable "storage_account_name" {
  description = "Storage Account name for OPA (3-24 lowercase alphanumeric). Empty = auto-generate a unique name. Required when create_storage_account = false."
  type        = string
  default     = ""
}

variable "storage_account_key" {
  description = "Storage Account access key (only used when create_storage_account = false)."
  type        = string
  default     = ""
  sensitive   = true
}

variable "storage_resource_group_name" {
  description = "Resource group for the OPA Storage Account. Empty = use the AKS cluster's resource group."
  type        = string
  default     = ""
}

variable "storage_account_replication_type" {
  description = "Storage Account replication (LRS, ZRS, GRS...)."
  type        = string
  default     = "LRS"
}

variable "storage_container_name" {
  description = "Blob container name that holds the OPA policy bundle."
  type        = string
  default     = "opa"
}

# =============================================================================
# OPA Configuration
# =============================================================================

variable "opa_namespace" {
  description = "Kubernetes namespace for OPA"
  type        = string
  default     = "opa"
}

variable "opa_image" {
  description = "OPA server container image"
  type        = string
  default     = "openpolicyagent/opa:0.68.0"
}

variable "opa_sidecar_image" {
  description = "Bundle-sync sidecar image (Azure CLI, has python3 for the local HTTP server)"
  type        = string
  default     = "mcr.microsoft.com/azure-cli:2.64.0"
}

variable "opa_sync_interval_seconds" {
  description = "Interval in seconds for the sidecar to poll Blob storage for bundle updates"
  type        = number
  default     = 60
}

variable "opa_bundle_name" {
  description = "Logical bundle name used in the OPA runtime config (services/bundles key)."
  type        = string
  default     = "riai-sec"
}

# --- Bundle metadata (tags on the uploaded blob) ---
variable "opa_policy_version" {
  description = "OPA policy version (e.g., v1, v2)"
  type        = string
  default     = "v1"
}

variable "opa_semantic_version" {
  description = "OPA bundle semantic version (e.g., 0.0.1-alpha)"
  type        = string
  default     = "0.0.1-alpha"
}

variable "opa_revision" {
  description = "Git revision (short SHA) of the policies repository"
  type        = string
  default     = "unknown"
}

variable "opa_github_run_id" {
  description = "GitHub Actions run ID that built this bundle"
  type        = string
  default     = "manual"
}

variable "opa_bearer_token" {
  description = "Optional: explicit OPA bearer token. If empty, a 64-character token is generated and stored in the Key Vault + a Kubernetes secret."
  type        = string
  default     = ""
  sensitive   = true
}

# =============================================================================
# OPA Resource Configuration
# =============================================================================

variable "opa_requests_cpu" {
  description = "CPU request for OPA container"
  type        = string
  default     = "50m"
}

variable "opa_requests_memory" {
  description = "Memory request for OPA container"
  type        = string
  default     = "320Mi"
}

variable "opa_limits_cpu" {
  description = "CPU limit for OPA container"
  type        = string
  default     = "100m"
}

variable "opa_limits_memory" {
  description = "Memory limit for OPA container"
  type        = string
  default     = "384Mi"
}

# =============================================================================
# Dynamic URL Configuration
# =============================================================================
# URLs are derived as https://{environment_name}.{domain_name}/opa. OPA is
# normally consumed in-cluster, so this is published for reference only (no
# ingress is created).
# =============================================================================

variable "domain_name" {
  description = "Base domain name for URL construction (e.g., app-coe.com)."
  type        = string
  default     = ""
}

variable "enable_https" {
  description = "Whether to use HTTPS for derived URLs"
  type        = bool
  default     = true
}

# =============================================================================
# Tagging Configuration
# =============================================================================

variable "client_id" {
  description = "Client identifier (e.g., devops03, pesb01)"
  type        = string
}

variable "product" {
  description = "Product name for resource tagging (e.g., common, tools, connectors)"
  type        = string
  default     = "common"
}

variable "owner" {
  description = "Owner team for resource tagging (e.g., SRE, PE)"
  type        = string
  default     = "SRE"
}

variable "managed_by" {
  description = "Team managing this infrastructure (optional, defaults to 'SRE IAC DevOps')"
  type        = string
  default     = "SRE IAC DevOps"
}

variable "tags" {
  description = "Additional tags to apply to resources (merged with common_tags)"
  type        = map(string)
  default     = {}
}
