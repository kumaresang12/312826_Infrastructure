# =============================================================================
# EKS Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
#
# Environment-specific settings come from GitHub environment variables:
#   - environment_name, aws_region, client_id, client_name
#
# Network configuration (VPC, subnets) is read from SSM Parameter Store,
# populated by the network pipeline.
# =============================================================================

# =============================================================================
# Dynamic URL Configuration
# =============================================================================
# Base domain name for URL construction.
# URLs are derived using the pattern: https://{environment_name}.{domain_name}/{service}
# Example: https://devops18.riai.accenture.com/keycloak
#
# domain_name is retrieved from GitHub environment variable: DOMAIN_NAME
# (passed via pipeline, not set here)
# =============================================================================

enable_https = true

# =============================================================================
# Keycloak Configuration
# =============================================================================

keycloak_realm_name = "riai-sec"

# =============================================================================
# Network Configuration
# =============================================================================

# VPN CIDR block for security group rules
vpn_cidr = "172.16.0.0/21"

# =============================================================================
# EKS Configuration
# =============================================================================

# EKS API endpoint access
eks_endpoint_private_access = true
eks_endpoint_public_access  = true

# EKS Access Configuration
eks_access_config_authentication_mode = "API_AND_CONFIG_MAP"

# EKS Additional Security Group Configuration
eks_create_additional_security_group = true
eks_additional_security_group_name   = null # Will auto-generate name

# EKS Add-ons Configuration (enabled by default)
eks_enable_coredns        = true
eks_enable_kube_proxy     = true
eks_enable_vpc_cni        = true
eks_enable_ebs_csi_driver = true
eks_enable_efs_csi_driver = true

eks_enable_s3_csi_driver  = true

# EKS Add-ons versions (DO NOT leave empty - latest versions may break app pods)
# The CloudWatch Observability addon auto-injects OTel into pods.
# Previously pinned to v4.x due to IMDS 403 errors crashing Python apps on
# startup — root cause was HttpPutResponseHopLimit=1 on all nodes (pod→node→IMDS
# requires 2 hops). Fixed by the launch template in modules/eks/main.tf which
# raises the hop limit to 2. The addon is now upgraded to v6.x.
# Pods that self-instrument (e.g. secgov audit consumers) must opt out of
# auto-injection to avoid a duplicate SDK pipeline:
#   instrumentation.opentelemetry.io/inject-python: "false"
# See: aws/secgov/modules/otel-monitoring/README.md
eks_addons_versions = {
  "amazon-cloudwatch-observability" = "v6.4.0-eksbuild.1"
  "coredns"                         = "v1.12.3-eksbuild.1"
  "kube-proxy"                      = "v1.34.0-eksbuild.2"
  "vpc-cni"                         = "v1.20.4-eksbuild.2"
  "aws-ebs-csi-driver"              = "v1.56.0-eksbuild.1"
  "aws-mountpoint-s3-csi-driver"    = "v2.7.0-eksbuild.1"
}

# Attach a launch template to permanently set HttpPutResponseHopLimit=2 on all nodes.
# Requires a full node group replacement — only enable during a planned maintenance window.
# Set to true in the target environment's tfvars when ready to apply.
eks_enable_imds_hop_limit_fix = false

# =============================================================================
# EFS Configuration
# =============================================================================

efs_performance_mode     = "generalPurpose"
efs_throughput_mode      = "bursting"
efs_encrypted            = true
efs_enable_backup_policy = true
efs_lifecycle_policy     = null

# =============================================================================
# ALB Configuration
# =============================================================================

alb_enable = true
# alb_certificate_arn is passed from GitHub environment settings via pipeline


# WAF - disabled by default, enabled per environment
alb_enable_waf = false

# =============================================================================
# Helm Add-ons Configuration
# =============================================================================

# AWS Load Balancer Controller
aws_load_balancer_controller_chart_version = "1.7.0"

# ExternalDNS - Using latest stable version
# Previous version 1.14.3 is no longer available in Bitnami repository (updated to 8.5.1)
external_dns_chart_version = "8.5.1"
external_dns_source        = ["ingress", "service"]

# cert-manager
cert_manager_chart_version = "v1.14.0"

# Cluster Autoscaler
cluster_autoscaler_chart_version = "9.53.0"

# =============================================================================
# GitHub OIDC IAM Role - Default Configuration
# =============================================================================
# Base configuration for GitHub Actions OIDC authentication.
# Environment-specific tfvars can override these defaults.
#
# To enable OIDC authentication, set in environment-specific tfvars:
#   github_org  = "your-organization"
#   github_repo = "your-repository"
#
# Role ARN derivation pattern:
#   arn:aws:iam::${AWS_ACCOUNT_ID}:role/github-actions-${environment_name}-deploy
# =============================================================================

# Terraform state bucket for GitHub Actions role permissions
# This allows the OIDC role to access the Terraform state backend
terraform_state_bucket = "s3-c4a-terraform-remote-state"

# DynamoDB table for state locking (optional)
# terraform_state_dynamodb_table = "terraform-state-lock"

# OIDC provider configuration
# Set to false if the OIDC provider already exists in the AWS account
github_oidc_create_provider = true

# =============================================================================
# NGINX Ingress Controller Configuration
# =============================================================================
# Deploys NGINX behind the ALB with /api/* rule.
# Apps add K8s Ingress manifests for sub-path routing (e.g., /api/security-api).
# Requires alb_enable = true.
# =============================================================================

nginx_ingress_enable            = true
nginx_ingress_chart_version     = "4.15.1"
nginx_ingress_namespace         = "ingress-nginx"
nginx_ingress_class_name        = "nginx"
nginx_ingress_node_port_http    = 30080
nginx_ingress_node_port_https   = 30443
nginx_ingress_alb_rule_priority = 200
# Path patterns routed to nginx-ingress (core API paths only)
# Note: Services like MinIO create their own listener rules that forward to nginx-ingress
nginx_ingress_alb_path_patterns = ["/api", "/api/*", "/riai", "/riai/*"]
nginx_ingress_replica_count     = 1 # Sandbox: single replica (scale up for prod)
nginx_ingress_requests_cpu      = "50m"
nginx_ingress_requests_memory   = "256Mi" # Right-sized at ~49% avg util
nginx_ingress_limits_cpu        = "100m"
nginx_ingress_limits_memory     = "320Mi"
