# =============================================================================
# SSM Parameter Store Inputs
# =============================================================================

# EKS Cluster Name from SSM (wenn nicht direkt angegeben)
data "aws_ssm_parameter" "eks_cluster_name" {
  count = var.eks_cluster_name == "" ? 1 : 0
  name  = "${local.ssm_prefix}/eks/cluster_name"
}

# Subdomain Name from SSM (for external URLs) - written by Foundation
# Optional: only read if url_subdomain is not provided (backwards compatible)
data "aws_ssm_parameter" "subdomain_name" {
  count = var.url_subdomain == "" ? 1 : 0
  name  = "${local.ssm_prefix}/environment/subdomain_name"
}

# Aurora connection details (only when using external database mode)
# The connection URL is assembled locally from these parts - the Aurora module
# does not need to know about LiteLLM specifically.
# Note: needs_aurora is defined in locals.tf

data "aws_ssm_parameter" "aurora_endpoint" {
  count = local.needs_aurora ? 1 : 0
  name  = "${local.ssm_prefix}/aurora/cluster_endpoint"
}

data "aws_ssm_parameter" "aurora_port" {
  count = local.needs_aurora ? 1 : 0
  name  = "${local.ssm_prefix}/aurora/port"
}

data "aws_ssm_parameter" "aurora_master_username" {
  count = local.needs_aurora ? 1 : 0
  name  = "${local.ssm_prefix}/aurora/master_username"
}

data "aws_ssm_parameter" "aurora_master_password" {
  count = local.needs_aurora ? 1 : 0
  name  = "${local.ssm_prefix}/aurora/master_password"
}

# Note: We don't read aurora/database_name from SSM since LiteLLM uses its own database name
# (var.litellm_database_name, default="litellm"). The database is created by the init job.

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

# -----------------------------------------------------------------------------
# Domain Name (from Foundation pipeline - for MCP URL construction)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "domain_name" {
  count = var.domain_name == "" ? 1 : 0
  name  = "${local.ssm_prefix}/environment/domain_name"
}
