# =============================================================================
# Local Values for SecGov
# =============================================================================

locals {
  # SSM Parameter Store prefix
  ssm_prefix = "/${var.environment_name}/riai"

  # S3 bucket naming convention
  s3_bucket_name = "${lower(var.client_id)}-${var.environment_name}-secgov-evidence"

  # EKS / OIDC values from SSM
  eks_cluster_name      = data.aws_ssm_parameter.eks_cluster_name.value
  eks_oidc_provider_arn = data.aws_ssm_parameter.eks_oidc_provider_arn.value
  eks_oidc_provider_url = data.aws_ssm_parameter.eks_oidc_provider_url.value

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
