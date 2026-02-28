# =============================================================================
# SSM Parameter Store Inputs
# =============================================================================

# EKS Cluster Name from SSM (wenn nicht direkt angegeben)
data "aws_ssm_parameter" "eks_cluster_name" {
  count = var.eks_cluster_name == "" ? 1 : 0
  name  = "/rai/${var.product}/${var.environment_name}/eks/cluster_name"
}

# Aurora Database URL (wenn Database-Persistenz aktiviert ist)
data "aws_ssm_parameter" "aurora_url" {
  count = var.litellm_use_database && var.litellm_database_url == "" ? 1 : 0
  name  = "/rai/${var.product}/${var.environment_name}/aurora/litellm_url"
}

# Optional: Redis URL für Caching (wenn verfügbar)
data "aws_ssm_parameter" "redis_url" {
  count = var.litellm_use_redis ? 1 : 0
  name  = "/rai/${var.product}/${var.environment_name}/redis/url"
}

# VPC ID (für Security Groups falls benötigt)
data "aws_ssm_parameter" "vpc_id" {
  count = var.lookup_vpc_from_ssm ? 1 : 0
  name  = "/rai/${var.product}/${var.environment_name}/network/vpc_id"
}
