# =============================================================================
# Local Variables
# =============================================================================

locals {
  ssm_prefix       = "/${var.environment_name}/riai"
  eks_cluster_name = var.eks_cluster_name != "" ? var.eks_cluster_name : data.aws_ssm_parameter.eks_cluster_name[0].value
  name_prefix      = "${var.environment_name}-${lower(var.client_id)}"

  common_tags = merge(
    var.common_tags,
    {
      EnvironmentName = var.environment_name
      Application     = "dynatrace"
      ClientId        = var.client_id
      Product         = var.product
      Owner           = var.owner
      ManagedBy       = var.managed_by
    },
    var.tags
  )
}
