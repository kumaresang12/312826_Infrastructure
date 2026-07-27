# =============================================================================
# Local Values for Keycloak
# =============================================================================

locals {
  # SSM Parameter Store prefix
  ssm_prefix = "/${var.environment_name}/riai"

  # IDP access gate role name — derived from the IDP alias so it stays consistent
  # if the IDP is ever renamed. e.g. "accenture-oidc" → "authorized_accenture-oidc"
  authorized_idp_role_name = "authorized_${var.oidc_identity_provider_alias}"

  # =============================================================================
  # Common tags for all resources
  # Note: CreatedDate is NOT included here because timestamp() changes on every apply
  # and causes resources to be replaced unnecessarily. Set CreatedDate manually if needed.
  # =============================================================================
  common_tags = merge(var.tags, {
    EnvironmentName = var.environment_name
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
    Application     = "keycloak"
  })
}
