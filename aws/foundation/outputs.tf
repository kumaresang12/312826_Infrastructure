# =============================================================================
# EKS Deployment Outputs
# =============================================================================
# These outputs are used for:
# - Local debugging and verification
# - YAML export for environment documentation
# - ConfigMap generation for applications
# =============================================================================

# =============================================================================
# Environment Information
# =============================================================================

output "environment_name" {
  description = "Environment name"
  value       = var.environment_name
}

output "environment_type" {
  description = "Environment type (sandbox, development, production)"
  value       = var.environment_type
}

output "aws_region" {
  description = "AWS region"
  value       = var.aws_region
}

# =============================================================================
# EKS Cluster Outputs
# =============================================================================

output "eks_cluster_name" {
  description = "EKS cluster name"
  value       = module.eks.cluster_name
}

output "eks_cluster_endpoint" {
  description = "EKS cluster API endpoint"
  value       = module.eks.cluster_endpoint
}

output "eks_cluster_version" {
  description = "Kubernetes version"
  value       = var.kubernetes_version
}

output "eks_oidc_provider_arn" {
  description = "EKS OIDC provider ARN for IRSA"
  value       = module.eks.oidc_provider_arn
}

output "eks_oidc_provider_url" {
  description = "EKS OIDC provider URL"
  value       = module.eks.oidc_provider_url
}

output "eks_node_group_name" {
  description = "EKS node group name"
  value       = module.eks.node_group_name
}

# =============================================================================
# Network Outputs
# =============================================================================

output "vpc_id" {
  description = "VPC ID"
  value       = local.resolved_vpc_id
  sensitive   = true
}

output "vpc_cidr" {
  description = "VPC CIDR block"
  value       = local.resolved_vpc_cidr
  sensitive   = true
}

output "eks_subnet_ids" {
  description = "Subnet IDs used for EKS worker nodes"
  value       = local.resolved_eks_subnet_ids
  sensitive   = true
}

output "gateway_subnet_ids" {
  description = "Public subnet IDs"
  value       = local.resolved_gateway_subnet_ids
  sensitive   = true
}

# =============================================================================
# EFS Outputs (conditional)
# =============================================================================

output "efs_enabled" {
  description = "Whether EFS is enabled"
  value       = var.efs_enable
}

output "efs_file_system_id" {
  description = "EFS file system ID"
  value       = var.efs_enable ? module.efs[0].efs_id : null
}

output "efs_dns_name" {
  description = "EFS DNS name"
  value       = var.efs_enable ? module.efs[0].efs_dns_name : null
}

# =============================================================================
# ALB Outputs (conditional)
# =============================================================================

output "alb_enabled" {
  description = "Whether ALB is enabled"
  value       = var.alb_enable
}

output "alb_arn" {
  description = "ARN of the Application Load Balancer"
  value       = var.alb_enable ? module.alb[0].alb_arn : null
}

output "alb_dns_name" {
  description = "DNS name of the Application Load Balancer"
  value       = var.alb_enable ? module.alb[0].alb_dns_name : null
}

output "alb_zone_id" {
  description = "Canonical hosted zone ID of the ALB"
  value       = var.alb_enable ? module.alb[0].alb_zone_id : null
}

output "alb_https_listener_arn" {
  description = "ARN of the HTTPS listener"
  value       = var.alb_enable ? module.alb[0].https_listener_arn : null
}

output "alb_security_group_id" {
  description = "ID of the ALB security group"
  value       = var.alb_enable ? module.alb[0].security_group_id : null
}

# =============================================================================
# Helm Addons Status
# =============================================================================

output "helm_addons_enabled" {
  description = "Helm addons configuration"
  value = {
    aws_load_balancer_controller = var.enable_aws_load_balancer_controller
    external_dns                 = var.enable_external_dns
    cert_manager                 = var.enable_cert_manager
    cluster_autoscaler           = var.enable_cluster_autoscaler
  }
}

# =============================================================================
# GitHub Actions OIDC Outputs
# =============================================================================
# These outputs enable GitHub Actions workflows to authenticate with AWS
# using OIDC federation. The role ARN can be derived from the account ID
# using the pattern: arn:aws:iam::${aws_account_id}:role/${role_name}
# =============================================================================

output "aws_account_id" {
  description = "AWS Account ID for ARN derivation in GitHub Actions"
  value       = data.aws_caller_identity.current.account_id
}

output "github_oidc_enabled" {
  description = "Whether GitHub OIDC IAM role is enabled"
  value       = var.enable_github_oidc && var.github_org != "" && var.github_repo != ""
}

output "github_oidc_role_name" {
  description = "Name of the GitHub Actions IAM role"
  value       = var.enable_github_oidc && var.github_org != "" && var.github_repo != "" ? module.github_oidc[0].role_name : null
}

output "github_oidc_role_arn" {
  description = "ARN of the GitHub Actions IAM role"
  value       = var.enable_github_oidc && var.github_org != "" && var.github_repo != "" ? module.github_oidc[0].role_arn : null
}

output "github_oidc_role_arn_pattern" {
  description = "Role ARN pattern for derivation: arn:aws:iam::{account_id}:role/{role_name}"
  value       = var.enable_github_oidc && var.github_org != "" && var.github_repo != "" ? module.github_oidc[0].role_arn_pattern : null
}

output "github_actions_config" {
  description = "Complete configuration for GitHub Actions workflow setup"
  value = var.enable_github_oidc && var.github_org != "" && var.github_repo != "" ? {
    role_arn              = module.github_oidc[0].role_arn
    role_name             = module.github_oidc[0].role_name
    aws_account_id        = module.github_oidc[0].aws_account_id
    aws_region            = var.aws_region
    environment           = var.environment_name
    oidc_provider_arn     = module.github_oidc[0].oidc_provider_arn
    allowed_environments  = local.github_oidc_environments
  } : null
}

# =============================================================================
# Dynamic URL Outputs
# =============================================================================
# These outputs provide dynamically constructed URLs using the pattern:
#   https://{environment_name}.{domain_name}/{service}
# Example: https://devops03.app-coe.com/keycloak
# =============================================================================

output "domain_name" {
  description = "Base domain name for URL construction"
  value       = var.domain_name
}

output "environment_base_url" {
  description = "Base URL for the environment (e.g., https://devops03.app-coe.com)"
  value       = local.environment_base_url
}

output "service_urls" {
  description = "Map of derived service URLs for this environment"
  value = var.domain_name != "" ? {
    base_url     = local.environment_base_url
    keycloak     = local.keycloak_external_url
    keycloak_realm = local.keycloak_realm_url
    temporal     = local.temporal_external_url
    milvus       = local.milvus_external_url
    opa          = local.opa_external_url
  } : null
}