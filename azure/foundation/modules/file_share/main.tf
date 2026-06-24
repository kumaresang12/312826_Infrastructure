# =============================================================================
# Foundation / File Share submodule - Main
# =============================================================================
# Parallels aws/foundation/modules/efs. Provides shared RWX storage for the
# cluster via Azure Files. The Azure File CSI driver (file.csi.azure.com) is
# built into AKS, so pods mount this share without any extra add-on.
#
#   - SMB  : Standard storage account, broadly compatible default.
#   - NFS  : Premium FileStorage (POSIX, closest to EFS). Requires network
#            restriction (allowed_subnet_ids) — NFS shares cannot be public.
# =============================================================================

terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.0.0"
    }
  }
}

locals {
  is_nfs = var.protocol == "NFS"

  account_tier             = local.is_nfs ? "Premium" : "Standard"
  account_kind             = local.is_nfs ? "FileStorage" : "StorageV2"
  account_replication_type = var.replication

  # NFS requires unencrypted-in-transit disabled differently; SMB keeps
  # https_traffic_only. NFS shares are secured at the network layer.
  https_traffic_only = local.is_nfs ? false : true

  restrict_network = length(var.allowed_subnet_ids) > 0
}

resource "azurerm_storage_account" "files" {
  name                = var.storage_account_name
  location            = var.location
  resource_group_name = var.resource_group_name

  account_tier             = local.account_tier
  account_kind             = local.account_kind
  account_replication_type = local.account_replication_type

  min_tls_version                 = "TLS1_2"
  https_traffic_only_enabled      = local.https_traffic_only
  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = true

  dynamic "network_rules" {
    for_each = local.restrict_network ? [1] : []
    content {
      default_action             = "Deny"
      virtual_network_subnet_ids = var.allowed_subnet_ids
      bypass                     = ["AzureServices"]
    }
  }

  tags = var.tags
}

resource "azurerm_storage_share" "share" {
  name               = var.share_name
  storage_account_id = azurerm_storage_account.files.id
  quota              = var.quota_gb
  enabled_protocol   = local.is_nfs ? "NFS" : "SMB"
}
