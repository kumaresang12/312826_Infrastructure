locals {
  ssm_prefix = "/${var.environment_name}/riai"

  eks_oidc_provider_arn = data.aws_ssm_parameter.eks_oidc_provider_arn.value
  eks_oidc_provider_url = data.aws_ssm_parameter.eks_oidc_provider_url.value
  oidc_issuer_id        = replace(local.eks_oidc_provider_url, "https://", "")

  common_tags = merge(var.tags, {
    EnvironmentName = var.environment_name
    ManagedBy       = "terraform"
    Application     = "buildkit"
  })
}
