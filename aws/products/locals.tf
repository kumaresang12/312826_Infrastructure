# =============================================================================
# Local Values for Products Module
# =============================================================================

locals {
  # SSM Parameter Store prefix
  ssm_prefix = "/${var.environment_name}/riai"

  # IDP access gate role name — derived from the IDP alias so it stays consistent
  # if the IDP is ever renamed. e.g. "accenture-oidc" → "authorized_accenture-oidc"
  authorized_idp_role_name = "authorized_${var.oidc_identity_provider_alias}"

  # =============================================================================
  # Dynamic URL Construction
  # =============================================================================

  # Resolve domain_name from variable or SSM
  resolved_domain_name = (
    var.domain_name != ""
    ? var.domain_name
    : (var.use_ssm_domain ? try(data.aws_ssm_parameter.domain_name[0].value, "") : "")
  )

  # Subdomain for external URLs (from Foundation SSM, defaults to environment_name)
  subdomain_name = try(data.aws_ssm_parameter.subdomain_name[0].value, var.environment_name)

  # URL protocol based on enable_https setting
  url_protocol = var.enable_https ? "https" : "http"

  # Base URL for the environment (e.g., https://devops18.riai.rockwellautomation.com)
  environment_base_url = (
    local.resolved_domain_name != ""
    ? "${local.url_protocol}://${local.subdomain_name}.${local.resolved_domain_name}"
    : ""
  )

  # =============================================================================
  # Common tags for all resources
  # =============================================================================
  common_tags = merge(var.tags, {
    EnvironmentName = var.environment_name
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
    Application     = "products"
  })
}
