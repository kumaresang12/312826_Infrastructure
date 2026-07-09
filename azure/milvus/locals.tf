# =============================================================================
# Local Values for Milvus (Azure)
# =============================================================================

locals {
  # Handover Key Vault secret-name prefix (see azure/parameter-store).
  #   ${environment_name}-${client_id}-<category>-<key>
  kv_prefix = "${var.environment_name}-${var.client_id}"

  # Common tags applied to the Azure resources this module creates
  # (Storage Account, Key Vault handover secrets, optional node pool).
  common_tags = merge(var.tags, {
    EnvironmentName = var.environment_name
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
    Application     = "milvus"
  })
}
