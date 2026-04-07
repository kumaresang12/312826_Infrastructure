# =============================================================================
# Local Values for SecGov
# =============================================================================

locals {
  # SSM Parameter Store prefix
  ssm_prefix = "/${var.environment_name}/riai"

  # EKS / OIDC values from SSM
  eks_cluster_name      = data.aws_ssm_parameter.eks_cluster_name.value
  eks_oidc_provider_arn = data.aws_ssm_parameter.eks_oidc_provider_arn.value
  eks_oidc_provider_url = data.aws_ssm_parameter.eks_oidc_provider_url.value

  # Keycloak external URL — resolved from SSM when enable_tenant_setup = true,
  # empty string otherwise (provider uses initial_login = false so it won't fail).
  keycloak_external_url = var.enable_tenant_setup ? data.aws_ssm_parameter.keycloak_external_url[0].value : ""

  # Common tags for all resources
  common_tags = merge(var.tags, {
    EnvironmentName = var.environment_name
    EnvironmentType = var.environment_type
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
    Application     = "secgov"
  })
}
