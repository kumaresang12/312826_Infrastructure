
# =============================================================================
# SSM Parameter Store Inputs
# =============================================================================
# Read configuration values from SSM Parameter Store that were
# created by the Foundation module.
# =============================================================================

# EKS Cluster Name (required if not provided as variable)
data "aws_ssm_parameter" "eks_cluster_name" {
  count = var.eks_cluster_name == "" ? 1 : 0
  name  = "${local.ssm_prefix}/eks/cluster_name"
}
