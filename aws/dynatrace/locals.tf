# =============================================================================
# Local Values
# =============================================================================

locals {
  ssm_prefix       = "/${var.environment_name}/riai"
  eks_cluster_name = var.eks_cluster_name != "" ? var.eks_cluster_name : data.aws_ssm_parameter.eks_cluster_name[0].value
  dynakube_name    = "${var.environment_name}-${lower(var.client_id)}-eks"

  common_tags = merge(var.tags, {
    EnvironmentName = var.environment_name
    EnvironmentType = var.environment_type
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
    Application     = "dynatrace"
  })
}
