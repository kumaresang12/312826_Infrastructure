# =============================================================================
# SSM Parameter Store - Write Outputs for Downstream Pipelines
# =============================================================================
# This file writes EKS and infrastructure configuration to SSM for consumption by:
# - Keycloak deployment pipeline
# - Milvus deployment pipeline
# - Temporal deployment pipeline
# - Other application deployments
# - ConfigMap generation pipelines
# =============================================================================

# Get current AWS account ID for resource naming
data "aws_caller_identity" "current" {}

# -----------------------------------------------------------------------------
# VPC Configuration Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "vpc_id" {
  name        = "${local.ssm_prefix}/vpc/id"
  type        = "String"
  value       = local.resolved_vpc_id
  description = "VPC ID for the environment"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "vpc_cidr" {
  name        = "${local.ssm_prefix}/vpc/cidr"
  type        = "String"
  value       = local.resolved_vpc_cidr
  description = "VPC CIDR block"
  overwrite   = true
  
  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# EKS Cluster Configuration Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "eks_cluster_name" {
  name        = "${local.ssm_prefix}/eks/cluster_name"
  type        = "String"
  value       = module.eks.cluster_name
  description = "EKS cluster name"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "eks_cluster_endpoint" {
  name        = "${local.ssm_prefix}/eks/cluster_endpoint"
  type        = "String"
  value       = module.eks.cluster_endpoint
  description = "EKS cluster API endpoint"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "eks_cluster_ca_certificate" {
  name        = "${local.ssm_prefix}/eks/cluster_ca_certificate"
  type        = "SecureString"
  value       = module.eks.cluster_certificate_authority_data
  description = "EKS cluster CA certificate (base64 encoded)"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "eks_oidc_provider_arn" {
  name        = "${local.ssm_prefix}/eks/oidc_provider_arn"
  type        = "String"
  value       = module.eks.oidc_provider_arn
  description = "EKS OIDC provider ARN for IRSA"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "eks_oidc_provider_url" {
  name        = "${local.ssm_prefix}/eks/oidc_provider_url"
  type        = "String"
  value       = module.eks.oidc_provider_url
  description = "EKS OIDC provider URL"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "eks_kubernetes_version" {
  name        = "${local.ssm_prefix}/eks/kubernetes_version"
  type        = "String"
  value       = var.kubernetes_version
  description = "Kubernetes version running on EKS"
  overwrite   = true
  
  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Subnet Configuration Outputs (for downstream services)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "eks_subnet_ids" {
  name        = "${local.ssm_prefix}/network/eks_subnet_ids"
  type        = "String"
  value       = join(",", local.resolved_eks_subnet_ids)
  description = "EKS worker node subnet IDs (comma-separated)"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "sql_subnet_ids" {
  name        = "${local.ssm_prefix}/network/sql_subnet_ids"
  type        = "String"
  value       = join(",", local.resolved_sql_subnet_ids)
  description = "Database subnet IDs (comma-separated)"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "gateway_subnet_ids" {
  name        = "${local.ssm_prefix}/network/gateway_subnet_ids"
  type        = "String"
  value       = join(",", local.resolved_gateway_subnet_ids)
  description = "Public/Gateway subnet IDs (comma-separated)"
  overwrite   = true
  
  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Aurora Configuration Outputs (conditional)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "aurora_cluster_endpoint" {
  count = var.aurora_enable ? 1 : 0
  
  name        = "${local.ssm_prefix}/aurora/cluster_endpoint"
  type        = "String"
  value       = module.aurora[0].cluster_endpoint
  description = "Aurora cluster writer endpoint"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "aurora_reader_endpoint" {
  count = var.aurora_enable ? 1 : 0
  
  name        = "${local.ssm_prefix}/aurora/reader_endpoint"
  type        = "String"
  value       = module.aurora[0].cluster_reader_endpoint
  description = "Aurora cluster reader endpoint"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "aurora_cluster_name" {
  count = var.aurora_enable ? 1 : 0
  
  name        = "${local.ssm_prefix}/aurora/cluster_name"
  type        = "String"
  value       = local.aurora_cluster_name
  description = "Aurora cluster identifier"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "aurora_database_name" {
  count = var.aurora_enable ? 1 : 0
  
  name        = "${local.ssm_prefix}/aurora/database_name"
  type        = "String"
  value       = var.aurora_database_name
  description = "Aurora default database name"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "aurora_port" {
  count = var.aurora_enable ? 1 : 0
  
  name        = "${local.ssm_prefix}/aurora/port"
  type        = "String"
  value       = "5432"
  description = "Aurora PostgreSQL port"
  overwrite   = true
  
  tags = local.common_tags
}

# Store Aurora credentials in Secrets Manager (more secure)
resource "aws_ssm_parameter" "aurora_master_username" {
  count = var.aurora_enable ? 1 : 0
  
  name        = "${local.ssm_prefix}/aurora/master_username"
  type        = "SecureString"
  value       = var.aurora_master_username
  description = "Aurora master username"
  overwrite   = true
  
  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# EFS Configuration Outputs (conditional)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "efs_file_system_id" {
  count = var.efs_enable ? 1 : 0
  
  name        = "${local.ssm_prefix}/efs/file_system_id"
  type        = "String"
  value       = module.efs[0].efs_id
  description = "EFS file system ID"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "efs_dns_name" {
  count = var.efs_enable ? 1 : 0
  
  name        = "${local.ssm_prefix}/efs/dns_name"
  type        = "String"
  value       = module.efs[0].efs_dns_name
  description = "EFS DNS name for mounting"
  overwrite   = true
  
  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Autoscaling Group Information (for downstream services)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "autoscaling_group_name" {
  name        = "${local.ssm_prefix}/autoscaling/group_name"
  type        = "String"
  value       = module.eks.node_group_autoscaling_group_name
  description = "EKS node group autoscaling group name"
  overwrite   = true
  
  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Environment Metadata
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "environment_name" {
  name        = "${local.ssm_prefix}/environment/name"
  type        = "String"
  value       = var.environment_name
  description = "Environment name"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "environment_type" {
  name        = "${local.ssm_prefix}/environment/type"
  type        = "String"
  value       = var.environment_type
  description = "Environment type (sandbox, development, production)"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "aws_account_id" {
  name        = "${local.ssm_prefix}/environment/aws_account_id"
  type        = "String"
  value       = data.aws_caller_identity.current.account_id
  description = "AWS Account ID"
  overwrite   = true
  
  tags = local.common_tags
}

resource "aws_ssm_parameter" "aws_region" {
  name        = "${local.ssm_prefix}/environment/aws_region"
  type        = "String"
  value       = var.aws_region
  description = "AWS Region"
  overwrite   = true
  
  tags = local.common_tags
}
