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
}

output "vpc_cidr" {
  description = "VPC CIDR block"
  value       = local.resolved_vpc_cidr
}

output "eks_subnet_ids" {
  description = "Subnet IDs used for EKS worker nodes"
  value       = local.resolved_eks_subnet_ids
}

output "sql_subnet_ids" {
  description = "Subnet IDs used for databases"
  value       = local.resolved_sql_subnet_ids
}

output "gateway_subnet_ids" {
  description = "Public subnet IDs"
  value       = local.resolved_gateway_subnet_ids
}

# =============================================================================
# Aurora Outputs (conditional)
# =============================================================================

output "aurora_enabled" {
  description = "Whether Aurora is enabled"
  value       = var.aurora_enable
}

output "aurora_cluster_endpoint" {
  description = "Aurora cluster writer endpoint"
  value       = var.aurora_enable ? module.aurora[0].cluster_endpoint : null
}

output "aurora_reader_endpoint" {
  description = "Aurora cluster reader endpoint"
  value       = var.aurora_enable ? module.aurora[0].cluster_reader_endpoint : null
}

output "aurora_database_name" {
  description = "Aurora default database name"
  value       = var.aurora_enable ? var.aurora_database_name : null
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
