# =============================================================================
# Local Values
# =============================================================================

locals {
  ssm_prefix       = "/${var.environment_name}/riai"
  eks_cluster_name = var.eks_cluster_name != "" ? var.eks_cluster_name : data.aws_ssm_parameter.eks_cluster_name[0].value
  dynakube_name    = "${var.environment_name}-${lower(var.client_id)}-eks"
}
