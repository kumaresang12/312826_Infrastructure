# =============================================================================
# Milvus Module - Variables (Azure)
# =============================================================================
# Azure-flavored mirror of aws/milvus/variables.tf. AWS-specific variables
# (aws_region, eks_cluster_name, S3 bucket/IRSA, EKS node group, ALB, VPC) are
# replaced by their Azure equivalents (subscription, Key Vault handover, AKS
# access, Storage Account, managed-disk StorageClass, AKS node pool).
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
  description = "Azure region for the Milvus Storage Account and node pool (e.g. eastus2)."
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
  description = "Publish Milvus handover secrets (namespace, endpoint, storage) to the Key Vault"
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
  description = "Create a new Storage Account + container for Milvus object storage. Set false to use an existing account (provide storage_account_name/key)."
  type        = bool
  default     = true
}

variable "storage_account_name" {
  description = "Storage Account name for Milvus (3-24 lowercase alphanumeric). Empty = auto-generate a unique name. Required when create_storage_account = false."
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
  description = "Resource group for the Milvus Storage Account. Empty = use the AKS cluster's resource group."
  type        = string
  default     = ""
}

variable "storage_account_replication_type" {
  description = "Storage Account replication (LRS, ZRS, GRS...). LRS is sufficient for a Milvus data store backed by its own redundancy."
  type        = string
  default     = "LRS"
}

variable "storage_container_name" {
  description = "Blob container name used by Milvus as its object-storage bucket."
  type        = string
  default     = "milvus"
}

variable "milvus_root_path" {
  description = "Object-storage root path (prefix inside the container) for Milvus data. MUST be non-empty — Milvus 2.6 StorageV2 (arrow filesystem) fails with 'CreateDir requires a non-empty path' when empty."
  type        = string
  default     = "file"
}

variable "blob_endpoint_suffix" {
  description = "Azure Blob endpoint host suffix used by Milvus (accessKey.blob.<suffix>). Public cloud = core.windows.net."
  type        = string
  default     = "core.windows.net"
}

variable "blob_soft_delete_retention_days" {
  description = "Blob soft-delete retention (days) on the Milvus Storage Account."
  type        = number
  default     = 7
}

# =============================================================================
# Milvus Configuration
# =============================================================================

variable "milvus_namespace" {
  description = "Kubernetes namespace for Milvus"
  type        = string
  default     = "milvus"
}

variable "milvus_release_name" {
  description = "Helm release name for Milvus"
  type        = string
  default     = "milvus"
}

variable "milvus_chart_version" {
  description = "Milvus Helm chart version (empty = latest)"
  type        = string
  default     = ""
}

variable "milvus_cluster_enabled" {
  description = "Enable Milvus cluster mode (distributed deployment)"
  type        = bool
  default     = true
}

variable "milvus_service_type" {
  description = "Kubernetes service type for Milvus (ClusterIP recommended — internal gRPC)"
  type        = string
  default     = "ClusterIP"
}

variable "milvus_service_port" {
  description = "Milvus service port"
  type        = number
  default     = 19530
}

# =============================================================================
# StorageClass (Azure Managed Disk) — replaces AWS gp3 EBS StorageClass
# =============================================================================

variable "create_storage_class" {
  description = "Create an Azure Managed Disk StorageClass for Milvus etcd/Pulsar PVCs. Set false to reuse an existing one (e.g. managed-csi)."
  type        = bool
  default     = true
}

variable "storage_class_name" {
  description = "Name of the StorageClass used by Milvus etcd/Pulsar PVCs."
  type        = string
  default     = "milvus-disk-sc"
}

variable "storage_class_sku" {
  description = "Azure Managed Disk SKU for the StorageClass (StandardSSD_LRS, Premium_LRS...)."
  type        = string
  default     = "StandardSSD_LRS"
}

variable "set_storage_class_default" {
  description = "Set the Milvus StorageClass as the cluster default StorageClass."
  type        = bool
  default     = false
}

# =============================================================================
# Dedicated AKS Node Pool — replaces AWS dedicated EKS node group
# =============================================================================

variable "enable_dedicated_node_pool" {
  description = "Create a dedicated AKS node pool (labeled nodeclass=milvus) and schedule Milvus onto it. Default false = run on the existing/default node pool."
  type        = bool
  default     = false
}

variable "node_pool_name" {
  description = "Name of the dedicated Milvus node pool (lowercase alphanumeric, <= 12 chars)."
  type        = string
  default     = "milvus"
}

variable "node_pool_vm_size" {
  description = "VM size for the dedicated Milvus node pool."
  type        = string
  default     = "Standard_D8s_v5"
}

variable "node_pool_os_disk_size_gb" {
  description = "OS disk size (GiB) for the dedicated Milvus node pool."
  type        = number
  default     = 200
}

variable "node_pool_enable_auto_scaling" {
  description = "Enable autoscaling on the dedicated Milvus node pool."
  type        = bool
  default     = true
}

variable "node_pool_node_count" {
  description = "Node count when autoscaling is disabled."
  type        = number
  default     = 2
}

variable "node_pool_min_count" {
  description = "Minimum nodes when autoscaling is enabled."
  type        = number
  default     = 2
}

variable "node_pool_max_count" {
  description = "Maximum nodes when autoscaling is enabled."
  type        = number
  default     = 3
}

variable "node_pool_zones" {
  description = "Availability zones for the dedicated Milvus node pool (empty = none)."
  type        = list(string)
  default     = []
}

variable "node_pool_subnet_id" {
  description = "Node (VNet) subnet ID for the dedicated Milvus node pool (empty = read from the network handover published by azure/network)."
  type        = string
  default     = ""
}

variable "node_pool_pod_subnet_id" {
  description = "Pod subnet ID for the dedicated Milvus node pool (empty = read from the network handover). Required by Azure CNI dynamic IP allocation — Azure enforces all-or-none pod subnets across node pools."
  type        = string
  default     = ""
}

variable "read_network_from_key_vault" {
  description = "Read the node + pod subnet IDs (for the dedicated node pool) from the network handover in the Key Vault (published by azure/network). Set false to supply node_pool_subnet_id + node_pool_pod_subnet_id explicitly."
  type        = bool
  default     = true
}

# =============================================================================
# Milvus HA / Coordinator Replicas
# =============================================================================

variable "root_coordinator_replicas" {
  description = "Number of root coordinator replicas"
  type        = number
  default     = 1
}

variable "index_coordinator_replicas" {
  description = "Number of index coordinator replicas"
  type        = number
  default     = 1
}

variable "query_coordinator_replicas" {
  description = "Number of query coordinator replicas"
  type        = number
  default     = 1
}

variable "data_coordinator_replicas" {
  description = "Number of data coordinator replicas"
  type        = number
  default     = 1
}

variable "proxy_replicas" {
  description = "Number of proxy replicas"
  type        = number
  default     = 1
}

variable "coordinator_active_standby" {
  description = "Enable active standby mode for coordinators (HA)"
  type        = bool
  default     = false
}

# =============================================================================
# Coordinator Resource Limits
# =============================================================================

variable "root_coordinator_cpu_limit" {
  description = "CPU limit for root coordinator"
  type        = string
  default     = "0.5"
}
variable "root_coordinator_memory_limit" {
  description = "Memory limit for root coordinator"
  type        = string
  default     = "1Gi"
}
variable "index_coordinator_cpu_limit" {
  description = "CPU limit for index coordinator"
  type        = string
  default     = "0.25"
}
variable "index_coordinator_memory_limit" {
  description = "Memory limit for index coordinator"
  type        = string
  default     = "256Mi"
}
variable "query_coordinator_cpu_limit" {
  description = "CPU limit for query coordinator"
  type        = string
  default     = "0.25"
}
variable "query_coordinator_memory_limit" {
  description = "Memory limit for query coordinator"
  type        = string
  default     = "256Mi"
}
variable "data_coordinator_cpu_limit" {
  description = "CPU limit for data coordinator"
  type        = string
  default     = "0.25"
}
variable "data_coordinator_memory_limit" {
  description = "Memory limit for data coordinator"
  type        = string
  default     = "256Mi"
}

# =============================================================================
# Proxy Resources
# =============================================================================

variable "proxy_cpu_limit" {
  description = "CPU limit for proxy"
  type        = string
  default     = "1"
}
variable "proxy_memory_limit" {
  description = "Memory limit for proxy"
  type        = string
  default     = "4Gi"
}
variable "proxy_cpu_request" {
  description = "CPU request for proxy"
  type        = string
  default     = "500m"
}
variable "proxy_memory_request" {
  description = "Memory request for proxy"
  type        = string
  default     = "2Gi"
}

# =============================================================================
# MixCoord Resources
# =============================================================================

variable "mixcoord_cpu_request" {
  description = "CPU request for mix coordinator"
  type        = string
  default     = "500m"
}
variable "mixcoord_memory_request" {
  description = "Memory request for mix coordinator"
  type        = string
  default     = "2Gi"
}
variable "mixcoord_cpu_limit" {
  description = "CPU limit for mix coordinator"
  type        = string
  default     = "1"
}
variable "mixcoord_memory_limit" {
  description = "Memory limit for mix coordinator"
  type        = string
  default     = "4Gi"
}

# =============================================================================
# etcd Configuration
# =============================================================================

variable "etcd_replicas" {
  description = "Number of etcd replicas"
  type        = number
  default     = 3
}
variable "etcd_storage_size" {
  description = "Storage size for etcd PVC"
  type        = string
  default     = "20Gi"
}
variable "etcd_cpu_request" {
  description = "CPU request for etcd"
  type        = string
  default     = "500m"
}
variable "etcd_memory_request" {
  description = "Memory request for etcd"
  type        = string
  default     = "2Gi"
}
variable "etcd_cpu_limit" {
  description = "CPU limit for etcd"
  type        = string
  default     = "1"
}
variable "etcd_memory_limit" {
  description = "Memory limit for etcd"
  type        = string
  default     = "4Gi"
}

# =============================================================================
# Pulsar Configuration
# =============================================================================

variable "pulsar_enabled" {
  description = "Enable Pulsar for message streaming"
  type        = bool
  default     = true
}
variable "pulsarv3_enabled" {
  description = "Enable Pulsar v3 (newer Milvus). Set false when using legacy pulsar."
  type        = bool
  default     = false
}

variable "pulsar_bookie_replicas" {
  description = "Number of Pulsar bookie replicas"
  type        = number
  default     = 3
}
variable "pulsar_bookie_cpu_request" {
  description = "CPU request for Pulsar bookie"
  type        = string
  default     = "500m"
}
variable "pulsar_bookie_cpu_limit" {
  description = "CPU limit for Pulsar bookie"
  type        = string
  default     = "1"
}
variable "pulsar_bookie_memory_request" {
  description = "Memory request for Pulsar bookie"
  type        = string
  default     = "4Gi"
}
variable "pulsar_bookie_memory_limit" {
  description = "Memory limit for Pulsar bookie"
  type        = string
  default     = "8Gi"
}

variable "pulsar_broker_replicas" {
  description = "Number of Pulsar broker replicas"
  type        = number
  default     = 2
}
variable "pulsar_broker_cpu_request" {
  description = "CPU request for Pulsar broker"
  type        = string
  default     = "500m"
}
variable "pulsar_broker_cpu_limit" {
  description = "CPU limit for Pulsar broker"
  type        = string
  default     = "1"
}
variable "pulsar_broker_memory_request" {
  description = "Memory request for Pulsar broker"
  type        = string
  default     = "2Gi"
}
variable "pulsar_broker_memory_limit" {
  description = "Memory limit for Pulsar broker"
  type        = string
  default     = "4Gi"
}

variable "pulsar_proxy_replicas" {
  description = "Number of Pulsar proxy replicas"
  type        = number
  default     = 2
}
variable "pulsar_proxy_cpu_request" {
  description = "CPU request for Pulsar proxy"
  type        = string
  default     = "250m"
}
variable "pulsar_proxy_cpu_limit" {
  description = "CPU limit for Pulsar proxy"
  type        = string
  default     = "500m"
}
variable "pulsar_proxy_memory_request" {
  description = "Memory request for Pulsar proxy"
  type        = string
  default     = "2Gi"
}
variable "pulsar_proxy_memory_limit" {
  description = "Memory limit for Pulsar proxy"
  type        = string
  default     = "4Gi"
}

variable "pulsar_zookeeper_replicas" {
  description = "Number of Pulsar Zookeeper replicas"
  type        = number
  default     = 3
}
variable "pulsar_zookeeper_cpu_request" {
  description = "CPU request for Pulsar Zookeeper"
  type        = string
  default     = "250m"
}
variable "pulsar_zookeeper_cpu_limit" {
  description = "CPU limit for Pulsar Zookeeper"
  type        = string
  default     = "500m"
}
variable "pulsar_zookeeper_memory_request" {
  description = "Memory request for Pulsar Zookeeper"
  type        = string
  default     = "1Gi"
}
variable "pulsar_zookeeper_memory_limit" {
  description = "Memory limit for Pulsar Zookeeper"
  type        = string
  default     = "2Gi"
}

variable "pulsar_autorecovery_cpu_request" {
  description = "CPU request for Pulsar autorecovery"
  type        = string
  default     = "100m"
}
variable "pulsar_autorecovery_cpu_limit" {
  description = "CPU limit for Pulsar autorecovery"
  type        = string
  default     = "250m"
}
variable "pulsar_autorecovery_memory_request" {
  description = "Memory request for Pulsar autorecovery"
  type        = string
  default     = "512Mi"
}
variable "pulsar_autorecovery_memory_limit" {
  description = "Memory limit for Pulsar autorecovery"
  type        = string
  default     = "1Gi"
}

# =============================================================================
# Streaming Node
# =============================================================================

variable "streaming_node_replicas" {
  description = "Number of streaming node replicas"
  type        = number
  default     = 1
}
variable "streaming_node_cpu_request" {
  description = "CPU request for streaming node"
  type        = string
  default     = "1"
}
variable "streaming_node_cpu_limit" {
  description = "CPU limit for streaming node"
  type        = string
  default     = "2"
}
variable "streaming_node_memory_request" {
  description = "Memory request for streaming node"
  type        = string
  default     = "4Gi"
}
variable "streaming_node_memory_limit" {
  description = "Memory limit for streaming node"
  type        = string
  default     = "8Gi"
}

# =============================================================================
# Data Node
# =============================================================================

variable "datanode_replicas" {
  description = "Number of data node replicas"
  type        = number
  default     = 1
}
variable "datanode_cpu_request" {
  description = "CPU request for data node"
  type        = string
  default     = "1"
}
variable "datanode_cpu_limit" {
  description = "CPU limit for data node"
  type        = string
  default     = "2"
}
variable "datanode_memory_request" {
  description = "Memory request for data node"
  type        = string
  default     = "4Gi"
}
variable "datanode_memory_limit" {
  description = "Memory limit for data node"
  type        = string
  default     = "8Gi"
}

# =============================================================================
# Index Node
# =============================================================================

variable "indexnode_replicas" {
  description = "Number of index node replicas"
  type        = number
  default     = 1
}
variable "indexnode_cpu_request" {
  description = "CPU request for index node"
  type        = string
  default     = "500m"
}
variable "indexnode_cpu_limit" {
  description = "CPU limit for index node"
  type        = string
  default     = "1"
}
variable "indexnode_memory_request" {
  description = "Memory request for index node"
  type        = string
  default     = "2Gi"
}
variable "indexnode_memory_limit" {
  description = "Memory limit for index node"
  type        = string
  default     = "4Gi"
}

# =============================================================================
# Query Node
# =============================================================================

variable "querynode_replicas" {
  description = "Number of query node replicas"
  type        = number
  default     = 1
}
variable "querynode_cpu_request" {
  description = "CPU request for query node"
  type        = string
  default     = "1"
}
variable "querynode_cpu_limit" {
  description = "CPU limit for query node"
  type        = string
  default     = "2"
}
variable "querynode_memory_request" {
  description = "Memory request for query node"
  type        = string
  default     = "4Gi"
}
variable "querynode_memory_limit" {
  description = "Memory limit for query node"
  type        = string
  default     = "8Gi"
}
variable "querynode_disk_size" {
  description = "Query node ephemeral-storage limit (used when mmap is enabled)"
  type        = string
  default     = "100Gi"
}
variable "querynode_mmap_enabled" {
  description = "Enable mmap for query node (serve data from disk instead of RAM)"
  type        = bool
  default     = false
}

# =============================================================================
# Dynamic URL Configuration
# =============================================================================
# URLs are derived as https://{environment_name}.{domain_name}/milvus.
# NOTE: azure/foundation does not publish a domain, so domain_name is supplied
# here (the workflow passes vars.DOMAIN_NAME). Milvus is normally consumed
# in-cluster, so this is published for reference only (no ingress is created).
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
