# =============================================================================
# SSM Parameter Store Inputs
# =============================================================================

# EKS Cluster Name from SSM (wenn nicht direkt angegeben)
data "aws_ssm_parameter" "eks_cluster_name" {
  count = var.eks_cluster_name == "" ? 1 : 0
  name  = "${local.ssm_prefix}/eks/cluster_name"
}

# Aurora Database URL (wenn Database-Persistenz aktiviert ist)
data "aws_ssm_parameter" "aurora_url" {
  count = var.litellm_use_database && var.litellm_database_url == "" ? 1 : 0
  name  = "${local.ssm_prefix}/aurora/litellm_url"
}

# Optional: Redis URL from SSM (if not provided via variable)
data "aws_ssm_parameter" "redis_url" {
  count = var.litellm_use_redis && var.litellm_redis_url == "" ? 1 : 0
  name  = "${local.ssm_prefix}/redis/url"
}
}
