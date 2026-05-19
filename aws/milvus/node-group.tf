# =============================================================================
# Milvus Dedicated EKS Node Group
# =============================================================================
# Creates a dedicated node group with taints/labels so only Milvus workloads
# are scheduled on these nodes.
# =============================================================================

resource "aws_eks_node_group" "milvus" {
  cluster_name    = local.eks_cluster_name
  node_group_name = "${var.environment_name}-${var.client_id}-milvus"
  node_role_arn   = local.eks_node_role_arn
  subnet_ids      = local.eks_subnet_ids

  capacity_type  = "ON_DEMAND"
  instance_types = var.node_group_instance_types
  ami_type       = "AL2023_x86_64_STANDARD"
  disk_size      = var.node_group_disk_size

  labels = {
    dedicated = "milvus"
  }

  taint {
    key    = "dedicated"
    value  = "milvus"
    effect = "NO_SCHEDULE"
  }

  scaling_config {
    desired_size = var.node_group_desired_size
    max_size     = var.node_group_max_size
    min_size     = var.node_group_min_size
  }

  update_config {
    max_unavailable = 1
  }

  tags = merge(local.common_tags, {
    dedicated = "milvus"
  })
}
