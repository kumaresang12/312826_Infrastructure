# =============================================================================
# Local Variables
# =============================================================================

locals {
  # EKS cluster name from variable or SSM
  eks_cluster_name = var.eks_cluster_name != "" ? var.eks_cluster_name : data.aws_ssm_parameter.eks_cluster_name[0].value

  # Common tags for all resources
  common_tags = {
    Environment = var.environment_name
    Application = "redis"
    ManagedBy   = var.managed_by
    ClientId    = var.client_id
    Product     = var.product
    Owner       = var.owner
  }

  # Redis connection info
  redis_host = "${var.redis_release_name}-master.${var.redis_namespace}.svc.cluster.local"
  redis_port = 6379
}
