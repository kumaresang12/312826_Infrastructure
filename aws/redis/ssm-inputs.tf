# =============================================================================
# SSM Parameter Store Inputs
# =============================================================================
# Read configuration values from SSM Parameter Store that were
# created by upstream modules (Foundation, Network).
# =============================================================================

# EKS Cluster Name (required for self-hosted Redis)
data "aws_ssm_parameter" "eks_cluster_name" {
  count = var.eks_cluster_name == "" ? 1 : 0
  name  = "${local.ssm_prefix}/eks/cluster_name"
}

# =============================================================================
# Network Configuration (required for managed ElastiCache)
# =============================================================================

data "aws_ssm_parameter" "vpc_id" {
  name = "${local.ssm_prefix}/network/vpc_id"
}

data "aws_ssm_parameter" "vpc_cidr" {
  name = "${local.ssm_prefix}/network/vpc_cidr"
}

data "aws_ssm_parameter" "sql_subnet_ids" {
  name = "${local.ssm_prefix}/network/sql_subnet_ids"
}
