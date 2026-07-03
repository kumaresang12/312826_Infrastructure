# =============================================================================
# Local Values for Keycloak (Azure)
# =============================================================================

locals {
  # Handover Key Vault secret-name prefix (see azure/parameter-store).
  #   ${environment_name}-${client_id}-<category>-<key>
  kv_prefix = "${var.environment_name}-${var.client_id}"

  # Common tags applied to the Azure resources this module creates
  # (Key Vault handover secrets). Parallels the AWS common_tags map.
  common_tags = merge(var.tags, {
    EnvironmentName = var.environment_name
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
    Application     = "keycloak"
  })
}
