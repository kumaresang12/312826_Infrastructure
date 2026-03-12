# =============================================================================
# SSM Parameter Store Inputs
# =============================================================================

# EKS Cluster Name from SSM (wenn nicht direkt angegeben)
data "aws_ssm_parameter" "eks_cluster_name" {
  count = var.eks_cluster_name == "" ? 1 : 0
  name  = "${local.ssm_prefix}/eks/cluster_name"
}

# Aurora Database URL (only when using external database mode)
data "aws_ssm_parameter" "aurora_url" {
  count = (var.litellm_database_mode == "external" || var.litellm_use_database) && var.litellm_database_url == "" ? 1 : 0
  name  = "${local.ssm_prefix}/aurora/litellm_url"
}

# Optional: Redis URL from SSM (if not provided via variable)
data "aws_ssm_parameter" "redis_url" {
  count = var.litellm_use_redis && var.litellm_redis_url == "" ? 1 : 0
  name  = "${local.ssm_prefix}/redis/url"
}

# -----------------------------------------------------------------------------
# VPC Configuration (from EKS pipeline - required for ALB integration)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "vpc_id" {
  count = var.enable_alb_integration ? 1 : 0
  name  = "${local.ssm_prefix}/vpc/id"
}

# -----------------------------------------------------------------------------
# ALB Configuration (from EKS pipeline - required for ALB integration)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "alb_https_listener_arn" {
  count = var.enable_alb_integration ? 1 : 0
  name  = "${local.ssm_prefix}/alb/https_listener_arn"
}

data "aws_ssm_parameter" "autoscaling_group_name" {
  count = var.enable_alb_integration && !var.use_nginx_ingress ? 1 : 0
  name  = "${local.ssm_prefix}/autoscaling/group_name"
}

# nginx_ingress target group ARN (required when use_nginx_ingress = true)
data "aws_ssm_parameter" "nginx_ingress_target_group_arn" {
  count = var.enable_alb_integration && var.use_nginx_ingress ? 1 : 0
  name  = "${local.ssm_prefix}/nginx_ingress/target_group_arn"
}
