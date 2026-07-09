# =============================================================================
# SSM Parameter Store - Read Dependencies from Previous Pipelines
# =============================================================================
# This file reads configuration values from upstream pipelines
# (Foundation, Keycloak) to enable loose coupling between deployment stages.
# =============================================================================

# Note: ssm_prefix is defined in locals.tf

# -----------------------------------------------------------------------------
# EKS Cluster Configuration (from Foundation/EKS pipeline)
# Required for Kubernetes provider (Canvas DB init resources)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "eks_cluster_name" {
  name = "${local.ssm_prefix}/eks/cluster_name"
}

# -----------------------------------------------------------------------------
# Keycloak Configuration (from Keycloak pipeline)
# Required for creating OIDC clients in products
# -----------------------------------------------------------------------------

data "aws_ssm_parameter" "keycloak_external_url" {
  name = "${local.ssm_prefix}/keycloak/external_url"
}

data "aws_ssm_parameter" "keycloak_admin_user" {
  name            = "${local.ssm_prefix}/keycloak/admin_user"
  with_decryption = true
}

# NOTE: keycloak_admin_password is passed via variable from pipeline secrets
# to avoid storing sensitive credentials in SSM that could be accessed by other services

data "aws_ssm_parameter" "keycloak_realm_name" {
  name = "${local.ssm_prefix}/keycloak/realm_name"
}

data "aws_ssm_parameter" "keycloak_oidc_provider" {
  name = "${local.ssm_prefix}/keycloak/oidc_provider"
}

data "aws_ssm_parameter" "keycloak_pkce_enabled" {
  name = "${local.ssm_prefix}/keycloak/pkce_enabled"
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

# Subdomain from Foundation (for external URLs)
# Optional: only read if use_ssm_domain is enabled (backwards compatible)
data "aws_ssm_parameter" "subdomain_name" {
  count = var.use_ssm_domain && var.domain_name == "" ? 1 : 0
  name  = "${local.ssm_prefix}/environment/subdomain_name"
}

# -----------------------------------------------------------------------------
# Network Configuration (from Network pipeline)
# Required for Neptune Analytics Graph (Enterprise Memory)
# -----------------------------------------------------------------------------

data "aws_ssm_parameter" "vpc_id" {
  count = var.enable_enterprise_memory ? 1 : 0
  name  = "${local.ssm_prefix}/network/vpc_id"
}

data "aws_ssm_parameter" "eks_subnet_ids" {
  count = var.enable_enterprise_memory ? 1 : 0
  name  = "${local.ssm_prefix}/network/eks_subnet_ids"
}

data "aws_subnets" "enterprise_memory_private_subnets" {
  count = var.enable_enterprise_memory ? 1 : 0

  filter {
    name   = "vpc-id"
    values = [data.aws_ssm_parameter.vpc_id[0].value]
  }

  filter {
    name   = "tag:kubernetes.io/role/internal-elb"
    values = ["1"]
  }
}

data "aws_subnet" "enterprise_memory_private_subnet_details" {
  for_each = var.enable_enterprise_memory ? toset(data.aws_subnets.enterprise_memory_private_subnets[0].ids) : []
  id       = each.value
}

data "aws_ssm_parameter" "eks_cluster_security_group_id" {
  count = var.enable_enterprise_memory ? 1 : 0
  name  = "${local.ssm_prefix}/eks/cluster_security_group_id"
}

# -----------------------------------------------------------------------------
# Local Variables - Resolved Values from SSM
# -----------------------------------------------------------------------------

locals {
  # EKS Configuration
  eks_cluster_name = data.aws_ssm_parameter.eks_cluster_name.value

  enterprise_memory_discovered_private_subnet_ids = var.enable_enterprise_memory ? sort([
    for subnet in data.aws_subnet.enterprise_memory_private_subnet_details : subnet.id
    if can(regex("PrivateSubnet0[34]$", lookup(subnet.tags, "Name", "")))
  ]) : []
  
  # Network Configuration (for Enterprise Memory Neptune Analytics)
  vpc_id                        = var.enable_enterprise_memory ? data.aws_ssm_parameter.vpc_id[0].value : ""
  private_subnet_ids            = var.enable_enterprise_memory ? (
    length(local.enterprise_memory_discovered_private_subnet_ids) > 0
    ? local.enterprise_memory_discovered_private_subnet_ids
    : split(",", data.aws_ssm_parameter.eks_subnet_ids[0].value)
  ) : []
  eks_cluster_security_group_id = var.enable_enterprise_memory ? data.aws_ssm_parameter.eks_cluster_security_group_id[0].value : ""

  # Keycloak Configuration
  # NOTE: keycloak_admin_password comes from variable (pipeline secrets)
  keycloak_external_url          = data.aws_ssm_parameter.keycloak_external_url.value
  keycloak_admin_user            = data.aws_ssm_parameter.keycloak_admin_user.value
  keycloak_admin_password        = var.keycloak_admin_password
  keycloak_realm_name            = data.aws_ssm_parameter.keycloak_realm_name.value
  keycloak_oidc_provider         = trimspace(data.aws_ssm_parameter.keycloak_oidc_provider.value)
  keycloak_enable_oidc_mappers   = local.keycloak_oidc_provider != ""
  keycloak_pkce_enabled_for_apps = lower(trimspace(data.aws_ssm_parameter.keycloak_pkce_enabled.value)) == "true"

  # Aurora Configuration (for Canvas database initialization)
  aurora_endpoint = var.aurora_endpoint != "" ? var.aurora_endpoint : try(data.aws_ssm_parameter.aurora_cluster_endpoint[0].value, "")

  # ALB Configuration (for marketplace .well-known listener rule)
  alb_https_listener_arn      = try(data.aws_ssm_parameter.alb_https_listener_arn[0].value, "")
  nginx_ingress_target_group_arn = try(data.aws_ssm_parameter.nginx_ingress_target_group_arn[0].value, "")
}

# -----------------------------------------------------------------------------
# Aurora Configuration (from Aurora pipeline)
# Required for Canvas database initialization
# -----------------------------------------------------------------------------

data "aws_ssm_parameter" "aurora_cluster_endpoint" {
  count = (var.enable_canvas || var.enable_control_tower || var.enable_enterprise_memory || var.enable_integration_hub || var.enable_tools) ? 1 : 0
  name  = "${local.ssm_prefix}/aurora/cluster_endpoint"
}

# -----------------------------------------------------------------------------
# ALB Configuration (from Foundation pipeline)
# Required for marketplace .well-known listener rule
# -----------------------------------------------------------------------------

data "aws_ssm_parameter" "alb_https_listener_arn" {
  count = var.enable_marketplace ? 1 : 0
  name  = "${local.ssm_prefix}/alb/https_listener_arn"
}

data "aws_ssm_parameter" "nginx_ingress_target_group_arn" {
  count = var.enable_marketplace ? 1 : 0
  name  = "${local.ssm_prefix}/nginx_ingress/target_group_arn"
}