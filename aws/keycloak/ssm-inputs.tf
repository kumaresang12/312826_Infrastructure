# =============================================================================
# SSM Parameter Store - Read Dependencies from Previous Pipelines
# =============================================================================
# This file reads configuration values that were written by upstream pipelines
# (EKS, Aurora, ALB) to enable loose coupling between deployment stages.
# =============================================================================

# Note: ssm_prefix is defined in locals.tf

# -----------------------------------------------------------------------------
# EKS Cluster Configuration (from EKS pipeline)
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
# VPC Configuration (from EKS pipeline)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "vpc_id" {
  name = "${local.ssm_prefix}/vpc/id"
}

# -----------------------------------------------------------------------------
# ALB Configuration (from EKS pipeline) - Optional for Keycloak
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "alb_https_listener_arn" {
  count = var.enable_alb_integration ? 1 : 0
  name  = "${local.ssm_prefix}/alb/https_listener_arn"
}

# -----------------------------------------------------------------------------
# Dynamic ASG Lookup from EKS Cluster
# -----------------------------------------------------------------------------
# Instead of reading a static SSM parameter, we dynamically find the ASG
# by searching for Auto Scaling Groups that belong to the EKS cluster.
# This ensures we always use the current ASG, even if Foundation recreates
# the node group with a different name.
# -----------------------------------------------------------------------------
data "aws_autoscaling_groups" "eks_node_groups" {
  count = var.enable_alb_integration ? 1 : 0

  filter {
    name   = "tag:eks:cluster-name"
    values = [data.aws_ssm_parameter.eks_cluster_name.value]
  }
}

# Validation: Ensure at least one ASG was found
resource "null_resource" "validate_asg_found" {
  count = var.enable_alb_integration ? 1 : 0

  lifecycle {
    precondition {
      condition     = length(data.aws_autoscaling_groups.eks_node_groups[0].names) > 0
      error_message = "No Auto Scaling Groups found for EKS cluster '${nonsensitive(data.aws_ssm_parameter.eks_cluster_name.value)}'. Ensure the EKS node group exists and has the 'eks:cluster-name' tag."
    }
  }
}

# -----------------------------------------------------------------------------
# Aurora/PostgreSQL Configuration (from Aurora pipeline)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "aurora_endpoint" {
  name = "${local.ssm_prefix}/aurora/cluster_endpoint"
}

data "aws_ssm_parameter" "aurora_database_name" {
  count = var.use_aurora_ssm ? 1 : 0
  name  = "${local.ssm_prefix}/aurora/database_name"
}

# -----------------------------------------------------------------------------
# Dynamic URL Configuration (from Foundation pipeline)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "domain_name" {
  count = var.use_ssm_domain && var.domain_name == "" ? 1 : 0
  name  = "${local.ssm_prefix}/environment/domain_name"
}

data "aws_ssm_parameter" "environment_base_url" {
  count = var.use_ssm_domain && var.domain_name == "" ? 1 : 0
  name  = "${local.ssm_prefix}/environment/base_url"
}

# -----------------------------------------------------------------------------
# Local Variables - Resolved Values from SSM
# -----------------------------------------------------------------------------
locals {
  # EKS Configuration
  eks_cluster_name      = data.aws_ssm_parameter.eks_cluster_name.value
  eks_cluster_endpoint  = data.aws_ssm_parameter.eks_cluster_endpoint.value
  eks_oidc_provider_arn = data.aws_ssm_parameter.eks_oidc_provider_arn.value
  eks_oidc_provider_url = data.aws_ssm_parameter.eks_oidc_provider_url.value

  # Extract OIDC issuer ID from the ARN for IAM role trust policy
  oidc_issuer_id = replace(local.eks_oidc_provider_url, "https://", "")

  # VPC Configuration
  vpc_id = data.aws_ssm_parameter.vpc_id.value

  # ALB Configuration (optional - only if enable_alb_integration is true)
  alb_https_listener_arn = var.enable_alb_integration ? data.aws_ssm_parameter.alb_https_listener_arn[0].value : ""
  
  # ASG Name - Dynamically queried from EKS cluster tags
  # This ensures we always use the current ASG, even after Foundation recreates the node group
  # Takes the first ASG found (there should be exactly one per cluster in normal cases)
  autoscaling_group_name = var.enable_alb_integration ? data.aws_autoscaling_groups.eks_node_groups[0].names[0] : ""

  # Aurora Configuration (optional SSM override)
  aurora_endpoint = var.use_aurora_ssm ? data.aws_ssm_parameter.aurora_endpoint.value : var.aurora_endpoint
  
  # =============================================================================
  # Dynamic URL Derivation
  # Priority: 1) Explicit variable, 2) SSM parameter
  # Pattern: https://{environment_name}.{domain_name}/keycloak
  # =============================================================================
  
  # Resolve domain_name from variable or SSM
  resolved_domain_name = (
    var.domain_name != "" 
    ? var.domain_name 
    : (var.use_ssm_domain ? try(data.aws_ssm_parameter.domain_name[0].value, "") : "")
  )
  
  # URL protocol based on enable_https setting
  url_protocol = var.enable_https ? "https" : "http"
  
  # Base URL for the environment (e.g., https://devops03.app-coe.com)
  environment_base_url = (
    local.resolved_domain_name != ""
    ? "${local.url_protocol}://${var.environment_name}.${local.resolved_domain_name}"
    : ""
  )
  
  # Keycloak external URL for SSO callbacks and external access
  keycloak_external_url = local.resolved_domain_name != "" ? "${local.environment_base_url}/keycloak" : ""
  
  # Keycloak realm URL for OIDC configuration
  keycloak_realm_url = local.resolved_domain_name != "" ? "${local.keycloak_external_url}/realms/${var.client_alias}" : ""
}