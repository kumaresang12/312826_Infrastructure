# =============================================================================
# OPA Object Storage — Azure Blob Storage (replaces aws/opa S3 bucket + IRSA)
# =============================================================================
# OPA loads its policy bundle from object storage via a sidecar. On AWS this was
# an S3 bucket read through IRSA; on Azure it is a Storage Account + blob
# container, and the sidecar authenticates with the storage account key (mounted
# from a Kubernetes secret).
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
  _env_clean = replace(lower(var.environment_name), "/[^a-z0-9]/", "")
  _env_part  = substr(local._env_clean, 0, min(9, length(local._env_clean)))

  # opa + up to 9 sanitized env chars + 6 random = ≤ 18 chars (< 24 limit).
  storage_account_name = (
    var.storage_account_name != ""
    ? var.storage_account_name
    : "opa${local._env_part}${random_string.sa_suffix[0].result}"
  )

  # Blob path for the policy bundle inside the container (mirrors the AWS
  # opa/bundles/ prefix).
  bundle_blob_name = "bundles/bundle.tar.gz"
}

# Storage Account for the OPA policy bundle.
resource "azurerm_storage_account" "opa" {
  count = var.create_storage_account ? 1 : 0

  name                = local.storage_account_name
  resource_group_name = local.storage_resource_group_name
  location            = var.location

  account_tier             = "Standard"
  account_replication_type = var.storage_account_replication_type
  account_kind             = "StorageV2"

  shared_access_key_enabled       = true
  allow_nested_items_to_be_public = false
  min_tls_version                 = "TLS1_2"

  blob_properties {
    versioning_enabled = true
  }

  tags = local.common_tags
}

# Blob container for the bundle.
resource "azurerm_storage_container" "opa" {
  count = var.create_storage_account ? 1 : 0

  name                  = var.storage_container_name
  storage_account_id    = azurerm_storage_account.opa[0].id
  container_access_type = "private"
}

# Upload the OPA policy bundle (mirrors aws_s3_object.opa_bundle).
resource "azurerm_storage_blob" "opa_bundle" {
  count = var.create_storage_account && fileexists("${path.module}/opa-config/bundle.tar.gz") ? 1 : 0

  name                   = local.bundle_blob_name
  storage_account_name   = azurerm_storage_account.opa[0].name
  storage_container_name = azurerm_storage_container.opa[0].name
  type                   = "Block"
  source                 = "${path.module}/opa-config/bundle.tar.gz"
  content_md5            = filemd5("${path.module}/opa-config/bundle.tar.gz")

  metadata = {
    policy_version   = var.opa_policy_version
    semantic_version = var.opa_semantic_version
    git_revision     = var.opa_revision
    github_run_id    = var.opa_github_run_id
    environment      = var.environment_name
    bundle_type      = "opa-bundle"
  }
}

locals {
  # Values consumed by the sidecar (opa-core.tf) to fetch the bundle from Blob.
  opa_storage_account_name = var.create_storage_account ? azurerm_storage_account.opa[0].name : var.storage_account_name
  opa_storage_account_key  = var.create_storage_account ? azurerm_storage_account.opa[0].primary_access_key : var.storage_account_key
  opa_storage_container    = var.storage_container_name
}
