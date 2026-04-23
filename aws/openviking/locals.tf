# =============================================================================
# Local Values for OpenViking
# =============================================================================

locals {
  # SSM Parameter Store prefix
  ssm_prefix = "/${var.environment_name}/riai"

  # =============================================================================
  # Common tags for all resources
  # Note: CreatedDate is NOT included here because timestamp() changes on every apply
  # and causes resources to be replaced unnecessarily. Set CreatedDate manually if needed.
  # =============================================================================
  common_tags = merge(var.tags, {
    EnvironmentName = var.environment_name
    EnvironmentType = var.environment_type
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
    Application     = "openviking"
  })
}
