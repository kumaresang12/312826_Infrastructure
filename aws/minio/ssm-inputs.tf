# =============================================================================
# SSM Parameter Store - Read Dependencies from Previous Pipelines
# =============================================================================
# This file reads configuration values that were written by upstream pipelines
# (EKS, Foundation) to enable loose coupling between deployment stages.
# =============================================================================

# -----------------------------------------------------------------------------
# EKS Cluster Configuration (from Foundation pipeline)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "eks_cluster_name" {
  name = "${local.ssm_prefix}/eks/cluster_name"
}

data "aws_ssm_parameter" "eks_cluster_endpoint" {
  name = "${local.ssm_prefix}/eks/cluster_endpoint"
}

data "aws_ssm_parameter" "eks_oidc_provider_arn" {
  name = "${local.ssm_prefix}/eks/oidc_provider_arn"
}

data "aws_ssm_parameter" "eks_oidc_provider_url" {
  name = "${local.ssm_prefix}/eks/oidc_provider_url"
}

# -----------------------------------------------------------------------------
# VPC Configuration (from Foundation pipeline)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "vpc_id" {
  name = "${local.ssm_prefix}/vpc/id"
}

# -----------------------------------------------------------------------------
# ALB Configuration (from Foundation pipeline) - Optional for MinIO
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "alb_https_listener_arn" {
  count = var.enable_alb_integration ? 1 : 0
  name  = "${local.ssm_prefix}/alb/https_listener_arn"
}

data "aws_ssm_parameter" "autoscaling_group_name" {
  count = var.enable_alb_integration && (!var.use_nginx_ingress || var.enable_minio_api_subdomain) ? 1 : 0
  name  = "${local.ssm_prefix}/autoscaling/group_name"
}

# -----------------------------------------------------------------------------
# NGINX Ingress Configuration (from Foundation pipeline) - For nginx mode
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "nginx_ingress_target_group_arn" {
  count = var.enable_alb_integration && var.use_nginx_ingress ? 1 : 0
  name  = "${local.ssm_prefix}/nginx_ingress/target_group_arn"
}

# -----------------------------------------------------------------------------
# Subdomain Configuration (from Foundation pipeline) - For external URLs
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "subdomain_name" {
  count = var.domain_name != "" ? 1 : 0
  name  = "${local.ssm_prefix}/environment/subdomain_name"
}
