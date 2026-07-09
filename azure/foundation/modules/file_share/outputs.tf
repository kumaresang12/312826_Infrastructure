# =============================================================================
# Foundation / File Share submodule - Outputs
# =============================================================================

output "storage_account_id" {
  value = azurerm_storage_account.files.id
}

output "storage_account_name" {
  value = azurerm_storage_account.files.name
}

output "primary_file_host" {
  value = azurerm_storage_account.files.primary_file_host
}

output "share_name" {
  value = azurerm_storage_share.share.name
}

output "share_url" {
  value = azurerm_storage_share.share.url
}
