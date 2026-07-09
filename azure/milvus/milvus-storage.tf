# =============================================================================
# Milvus Object Storage — Azure Blob Storage (replaces aws/milvus/milvus-s3.tf)
# =============================================================================
# Milvus stores vector segments/indexes in object storage. On AWS this was an
# S3 bucket accessed via IRSA; on Azure it is a Storage Account (StorageV2) with
# a blob container, accessed by the Milvus "azure" cloud provider using the
# storage account name (accessKey) + access key (secretKey).
#
# The bundled MinIO is disabled (minio.enabled=false) in milvus-core.tf and the
# externalS3 block points at this account with cloudProvider = "azure".
# =============================================================================

# Unique, DNS-safe storage account name (3-24 lowercase alphanumeric).
resource "random_string" "sa_suffix" {
  count = var.storage_account_name == "" ? 1 : 0

  length  = 6
  special = false
  upper   = false
  numeric = true
}

locals {
  # milvus + up to 8 sanitized env chars + 6 random = ≤ 20 chars (< 24 limit).
  _env_clean = replace(lower(var.environment_name), "/[^a-z0-9]/", "")
  _env_part  = substr(local._env_clean, 0, min(8, length(local._env_clean)))

  storage_account_name = (
    var.storage_account_name != ""
    ? var.storage_account_name
    : "milvus${local._env_part}${random_string.sa_suffix[0].result}"
  )
}

# Storage Account for Milvus object storage
resource "azurerm_storage_account" "milvus" {
  count = var.create_storage_account ? 1 : 0

  name                = local.storage_account_name
  resource_group_name = local.storage_resource_group_name
  location            = var.location

  account_tier             = "Standard"
  account_replication_type = var.storage_account_replication_type
  account_kind             = "StorageV2"

  # Milvus authenticates with the account access key (shared key), so keep it
  # enabled. TLS 1.2 minimum; disallow public blob access.
  shared_access_key_enabled       = true
  allow_nested_items_to_be_public = false
  min_tls_version                 = "TLS1_2"

  blob_properties {
    delete_retention_policy {
      days = var.blob_soft_delete_retention_days
    }
  }

  tags = local.common_tags
}

# Blob container that Milvus uses as its "bucket".
resource "azurerm_storage_container" "milvus" {
  count = var.create_storage_account ? 1 : 0

  name                  = var.storage_container_name
  storage_account_id    = azurerm_storage_account.milvus[0].id
  container_access_type = "private"
}

locals {
  # Values fed to the Milvus externalS3 (azure) block in milvus-core.tf.
  milvus_storage_account_name = var.create_storage_account ? azurerm_storage_account.milvus[0].name : var.storage_account_name
  milvus_storage_account_key  = var.create_storage_account ? azurerm_storage_account.milvus[0].primary_access_key : var.storage_account_key
  milvus_storage_container    = var.storage_container_name
}
