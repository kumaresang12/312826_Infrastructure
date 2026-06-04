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

output "aws_account_id" {
  description = "AWS Account ID for reference"
  value       = data.aws_caller_identity.current.account_id
}

# =============================================================================
# Dynamic URL Outputs
# =============================================================================
# These outputs provide dynamically constructed URLs using the pattern:
#   https://{environment_name}.{domain_name}/{service}
# Example: https://devops03.riai.accenture.com/keycloak
# =============================================================================

output "domain_name" {
  description = "Base domain name for URL construction"
  value       = var.domain_name
  sensitive   = true
}

output "environment_base_url" {
  description = "Base URL for the environment (e.g., https://devops03.riai.accenture.com)"
  value       = local.environment_base_url
  sensitive   = true
}

# =============================================================================
# NGINX Ingress Controller Outputs (conditional)
# =============================================================================

output "nginx_ingress_enabled" {
  description = "Whether NGINX Ingress Controller is enabled"
  value       = var.alb_enable && var.nginx_ingress_enable
}

output "nginx_ingress_class_name" {
  description = "IngressClass name for applications to reference"
  value       = var.alb_enable && var.nginx_ingress_enable ? module.nginx_ingress[0].ingress_class_name : null
}

output "nginx_ingress_namespace" {
  description = "Kubernetes namespace of the NGINX Ingress Controller"
  value       = var.alb_enable && var.nginx_ingress_enable ? module.nginx_ingress[0].namespace : null
}

output "nginx_ingress_target_group_arn" {
  description = "ARN of the ALB target group for NGINX Ingress"
  value       = var.alb_enable && var.nginx_ingress_enable ? module.nginx_ingress[0].target_group_arn : null
}

# =============================================================================
# Dynatrace Outputs (conditional)
# =============================================================================

output "dynatrace_enabled" {
  description = "Whether Dynatrace is enabled"
  value       = var.enable_dynatrace
}

output "dynatrace_namespace" {
  description = "Kubernetes namespace where Dynatrace is deployed"
  value       = var.enable_dynatrace ? module.dynatrace[0].namespace : null
}

output "dynatrace_dynakube_name" {
  description = "Name of the DynKube custom resource"
  value       = var.enable_dynatrace ? module.dynatrace[0].dynakube_name : null
}
