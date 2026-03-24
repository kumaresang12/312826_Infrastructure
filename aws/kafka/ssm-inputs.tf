# =============================================================================
# SSM Parameter Store Inputs
# =============================================================================

# EKS Cluster Name from SSM
data "aws_ssm_parameter" "eks_cluster_name" {
  count = var.eks_cluster_name == "" ? 1 : 0
  name  = "${local.ssm_prefix}/eks/cluster_name"
}
