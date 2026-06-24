locals {
  ssm_prefix = "/${var.environment_name}/riai"

  eks_oidc_provider_arn = data.aws_ssm_parameter.eks_oidc_provider_arn.value
  eks_oidc_provider_url = data.aws_ssm_parameter.eks_oidc_provider_url.value
  oidc_issuer_id        = replace(local.eks_oidc_provider_url, "https://", "")

  # S3 bucket where agent source zips are uploaded before BuildKit pulls them.
  # Currently the canvas-ide VSCode uploads bucket (construct-uploads/ prefix).
  # TODO: update if agent builds move to a dedicated bucket or if additional
  # upload sources beyond canvas-ide are introduced.
  s3_build_bucket = "riai-${var.environment_name}-vscode-uploads"

  common_tags = merge(var.tags, {
    EnvironmentName = var.environment_name
    ManagedBy       = "opentofu"
    Application     = "buildkit"
  })
}
