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

resource "aws_ssm_parameter" "gateway_subnet_ids" {
  name        = "${local.ssm_prefix}/network/gateway_subnet_ids"
  type        = "String"
  value       = join(",", local.resolved_gateway_subnet_ids)
  description = "Public/Gateway subnet IDs (comma-separated)"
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

# -----------------------------------------------------------------------------
# ALB Configuration Outputs (conditional)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "alb_https_listener_arn" {
  count = var.alb_enable ? 1 : 0

  name        = "${local.ssm_prefix}/alb/https_listener_arn"
  type        = "String"
  value       = module.alb[0].https_listener_arn
  description = "ARN of the HTTPS listener for the ALB"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "alb_arn" {
  count = var.alb_enable ? 1 : 0

  name        = "${local.ssm_prefix}/alb/arn"
  type        = "String"
  value       = module.alb[0].alb_arn
  description = "ARN of the Application Load Balancer"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "alb_dns_name" {
  count = var.alb_enable ? 1 : 0

  name        = "${local.ssm_prefix}/alb/dns_name"
  type        = "String"
  value       = module.alb[0].alb_dns_name
  description = "DNS name of the Application Load Balancer"
  overwrite   = true

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# GitHub Actions OIDC Configuration (conditional)
# These parameters enable GitHub Actions workflows to derive the IAM role ARN
# using the pattern: arn:aws:iam::${aws_account_id}:role/${role_name}
# -----------------------------------------------------------------------------

resource "aws_ssm_parameter" "github_oidc_role_name" {
  count = var.enable_github_oidc && var.github_org != "" && var.github_repo != "" ? 1 : 0

  name        = "${local.ssm_prefix}/github-oidc/role_name"
  type        = "String"
  value       = module.github_oidc[0].role_name
  description = "GitHub Actions IAM role name for ARN derivation"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "github_oidc_role_arn" {
  count = var.enable_github_oidc && var.github_org != "" && var.github_repo != "" ? 1 : 0

  name        = "${local.ssm_prefix}/github-oidc/role_arn"
  type        = "String"
  value       = module.github_oidc[0].role_arn
  description = "GitHub Actions IAM role ARN for OIDC authentication"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "github_oidc_provider_arn" {
  count = var.enable_github_oidc && var.github_org != "" && var.github_repo != "" ? 1 : 0

  name        = "${local.ssm_prefix}/github-oidc/provider_arn"
  type        = "String"
  value       = module.github_oidc[0].oidc_provider_arn
  description = "GitHub OIDC provider ARN"
  overwrite   = true

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Dynamic URL Configuration
# These parameters enable downstream services to derive URLs consistently.
# Pattern: https://{environment_name}.{domain_name}/{service}
# -----------------------------------------------------------------------------

resource "aws_ssm_parameter" "domain_name" {
  count = var.domain_name != "" ? 1 : 0

  name        = "${local.ssm_prefix}/environment/domain_name"
  type        = "String"
  value       = var.domain_name
  description = "Base domain name for URL construction"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "environment_base_url" {
  count = var.domain_name != "" ? 1 : 0

  name        = "${local.ssm_prefix}/environment/base_url"
  type        = "String"
  value       = local.environment_base_url
  description = "Base URL for the environment (e.g., https://devops03.app-coe.com)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_external_url" {
  count = var.domain_name != "" ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/external_url"
  type        = "String"
  value       = local.keycloak_external_url
  description = "External URL for Keycloak access (e.g., https://devops03.app-coe.com/keycloak)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_realm_url" {
  count = var.domain_name != "" ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/realm_url"
  type        = "String"
  value       = local.keycloak_realm_url
  description = "Keycloak realm URL for OIDC configuration"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "temporal_external_url" {
  count = var.domain_name != "" ? 1 : 0

  name        = "${local.ssm_prefix}/temporal/external_url"
  type        = "String"
  value       = local.temporal_external_url
  description = "External URL for Temporal UI access (e.g., https://devops03.app-coe.com/temporal)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "milvus_external_url" {
  count = var.domain_name != "" ? 1 : 0

  name        = "${local.ssm_prefix}/milvus/external_url"
  type        = "String"
  value       = local.milvus_external_url
  description = "External URL for Milvus access (e.g., https://devops03.app-coe.com/milvus)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_external_url" {
  count = var.domain_name != "" ? 1 : 0

  name        = "${local.ssm_prefix}/opa/external_url"
  type        = "String"
  value       = local.opa_external_url
  description = "External URL for OPA access (e.g., https://devops03.app-coe.com/opa)"
  overwrite   = true

  tags = local.common_tags
}