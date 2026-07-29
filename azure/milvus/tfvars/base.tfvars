# =============================================================================
# Milvus Module - Shared tfvars (all environment types)
# =============================================================================
# Core identity/handover variables (environment_name, location, subscription_id,
# client_id, product, owner, key_vault_name, key_vault_resource_group_name,
# managed_by, domain_name) are passed via -var by the workflow.

milvus_namespace    = "milvus"
milvus_release_name = "milvus"

# Read AKS coordinates from the shared handover Key Vault.
read_aks_from_key_vault = true
aks_use_admin_config    = true

# Object storage: create a dedicated Storage Account + container (Azure Blob).
create_storage_account = true
storage_container_name = "milvus"

# etcd/Pulsar PVCs use an Azure Managed Disk StorageClass created by this module.
create_storage_class = true
storage_class_name   = "milvus-disk-sc"
storage_class_sku    = "StandardSSD_LRS"

# Run on the existing/default AKS node pool by default (enable for production).
enable_dedicated_node_pool = false

# Publish milvus handover (namespace, endpoint, storage) to the Key Vault.
publish_handover_outputs = true

enable_https = true
