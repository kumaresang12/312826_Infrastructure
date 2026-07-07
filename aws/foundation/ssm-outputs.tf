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

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "vpc_cidr" {
  name        = "${local.ssm_prefix}/vpc/cidr"
  type        = "String"
  value       = local.resolved_vpc_cidr
  description = "VPC CIDR block"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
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

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "eks_cluster_endpoint" {
  name        = "${local.ssm_prefix}/eks/cluster_endpoint"
  type        = "String"
  value       = module.eks.cluster_endpoint
  description = "EKS cluster API endpoint"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "eks_cluster_ca_certificate" {
  name        = "${local.ssm_prefix}/eks/cluster_ca_certificate"
  type        = "SecureString"
  value       = module.eks.cluster_certificate_authority_data
  description = "EKS cluster CA certificate (base64 encoded)"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "eks_oidc_provider_arn" {
  name        = "${local.ssm_prefix}/eks/oidc_provider_arn"
  type        = "String"
  value       = module.eks.oidc_provider_arn
  description = "EKS OIDC provider ARN for IRSA"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "eks_oidc_provider_url" {
  name        = "${local.ssm_prefix}/eks/oidc_provider_url"
  type        = "String"
  value       = module.eks.oidc_provider_url
  description = "EKS OIDC provider URL"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "eks_kubernetes_version" {
  name        = "${local.ssm_prefix}/eks/kubernetes_version"
  type        = "String"
  value       = var.kubernetes_version
  description = "Kubernetes version running on EKS"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "eks_node_role_arn" {
  name        = "${local.ssm_prefix}/eks/node_role_arn"
  type        = "String"
  value       = module.eks.node_group_iam_role_arn
  description = "IAM role ARN for EKS node groups"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "eks_cluster_security_group_id" {
  name        = "${local.ssm_prefix}/eks/cluster_security_group_id"
  type        = "String"
  value       = module.eks.cluster_security_group_id
  description = "EKS cluster security group ID"
  overwrite   = true

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

# -----------------------------------------------------------------------------
# Network Subnet Configuration
# NOTE: eks_subnet_ids and gateway_subnet_ids are managed by the Network module
# and read as data sources in ssm-inputs.tf. They are NOT written here to avoid
# circular dependency and deletion during 'tofu destroy'.
# -----------------------------------------------------------------------------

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

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "efs_dns_name" {
  count = var.efs_enable ? 1 : 0
  
  name        = "${local.ssm_prefix}/efs/dns_name"
  type        = "String"
  value       = module.efs[0].efs_dns_name
  description = "EFS DNS name for mounting"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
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

  lifecycle {
    ignore_changes = [insecure_value]
  }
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

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "environment_type" {
  name        = "${local.ssm_prefix}/environment/type"
  type        = "String"
  value       = var.environment_type
  description = "Environment type (sandbox, development, production)"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "aws_account_id" {
  name        = "${local.ssm_prefix}/environment/aws_account_id"
  type        = "String"
  value       = data.aws_caller_identity.current.account_id
  description = "AWS Account ID"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "aws_region" {
  name        = "${local.ssm_prefix}/environment/aws_region"
  type        = "String"
  value       = var.aws_region
  description = "AWS Region"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "subdomain_name" {
  name        = "${local.ssm_prefix}/environment/subdomain_name"
  type        = "String"
  value       = local.subdomain_name
  description = "Subdomain for external URLs (may differ from environment_name for Blue-Green deployments)"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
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

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "alb_arn" {
  count = var.alb_enable ? 1 : 0

  name        = "${local.ssm_prefix}/alb/arn"
  type        = "String"
  value       = module.alb[0].alb_arn
  description = "ARN of the Application Load Balancer"
  overwrite   = true

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "alb_dns_name" {
  count = var.alb_enable ? 1 : 0

  name        = "${local.ssm_prefix}/alb/dns_name"
  type        = "String"
  value       = module.alb[0].alb_dns_name
  description = "DNS name of the Application Load Balancer"
  overwrite   = true

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "alb_logs_bucket_name" {
  count = var.alb_enable && var.alb_enable_access_logs ? 1 : 0

  name        = "${local.ssm_prefix}/alb/logs_bucket_name"
  type        = "String"
  value       = aws_s3_bucket.alb_logs[0].id
  description = "Name of the S3 bucket containing ALB access logs"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "alb_logs_bucket_arn" {
  count = var.alb_enable && var.alb_enable_access_logs ? 1 : 0

  name        = "${local.ssm_prefix}/alb/logs_bucket_arn"
  type        = "String"
  value       = aws_s3_bucket.alb_logs[0].arn
  description = "ARN of the S3 bucket containing ALB access logs"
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

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "environment_base_url" {
  count = var.domain_name != "" ? 1 : 0

  name        = "${local.ssm_prefix}/environment/base_url"
  type        = "String"
  value       = local.environment_base_url
  description = "Base URL for the environment (e.g., https://devops03.riai.accenture.com)"
  overwrite   = true

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

# -----------------------------------------------------------------------------
# NGINX Ingress Controller Outputs (conditional)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "nginx_ingress_class_name" {
  count = var.alb_enable && var.nginx_ingress_enable ? 1 : 0

  name        = "${local.ssm_prefix}/nginx_ingress/ingress_class_name"
  type        = "String"
  value       = module.nginx_ingress[0].ingress_class_name
  description = "IngressClass name for applications to reference in Ingress manifests"
  overwrite   = true

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "nginx_ingress_target_group_arn" {
  count = var.alb_enable && var.nginx_ingress_enable ? 1 : 0

  name        = "${local.ssm_prefix}/nginx_ingress/target_group_arn"
  type        = "String"
  value       = module.nginx_ingress[0].target_group_arn
  description = "ARN of the nginx-ingress ALB target group (for services to create their own listener rules)"
  overwrite   = true

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "nginx_ingress_namespace" {
  count = var.alb_enable && var.nginx_ingress_enable ? 1 : 0

  name        = "${local.ssm_prefix}/nginx_ingress/namespace"
  type        = "String"
  value       = module.nginx_ingress[0].namespace
  description = "Kubernetes namespace where NGINX Ingress Controller is deployed"
  overwrite   = true

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "nginx_ingress_api_base_path" {
  count = var.alb_enable && var.nginx_ingress_enable ? 1 : 0

  name        = "${local.ssm_prefix}/nginx_ingress/api_base_path"
  type        = "String"
  value       = "/api"
  description = "Base path on the ALB routed to NGINX Ingress Controller"
  overwrite   = true

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}