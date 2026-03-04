# =============================================================================
# Local Variables
# =============================================================================

locals {
  # SSM prefix consistent with other modules
  ssm_prefix = "/${var.environment_name}/riai"

  # EKS cluster name from variable or SSM
  eks_cluster_name = var.eks_cluster_name != "" ? var.eks_cluster_name : data.aws_ssm_parameter.eks_cluster_name[0].value

  # Common tags for all resources
  common_tags = merge(
    {
      EnvironmentName = var.environment_name
      EnvironmentType = var.environment_type
      Application     = "litellm"
      ClientId        = var.client_id
      Product         = var.product
      Owner           = var.owner
      ManagedBy       = var.managed_by
    },
    var.tags
  )

  # LiteLLM connection info
  litellm_host = "${var.litellm_release_name}.${var.litellm_namespace}.svc.cluster.local"
  litellm_port = var.litellm_service_port
  litellm_url  = "http://${local.litellm_host}:${local.litellm_port}"

  # Database URL from variable or SSM (Aurora)
  database_url = var.litellm_use_database ? (
    var.litellm_database_url != "" ? var.litellm_database_url : try(data.aws_ssm_parameter.aurora_url[0].value, "")
  ) : ""
}
