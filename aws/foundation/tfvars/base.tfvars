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
eks_additional_security_group_name   = null  # Will auto-generate name

# EKS Add-ons Configuration (enabled by default)
eks_enable_coredns        = true
eks_enable_kube_proxy     = true
eks_enable_vpc_cni        = true
eks_enable_ebs_csi_driver = true
eks_enable_efs_csi_driver = true

# EKS Add-ons versions (optional - uses latest compatible if not specified)
eks_addons_versions = {}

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

# =============================================================================
# Helm Add-ons Configuration
# =============================================================================

# AWS Load Balancer Controller
aws_load_balancer_controller_chart_version = "1.7.0"

# ExternalDNS
external_dns_chart_version = "1.14.3"
external_dns_source        = ["ingress", "service"]

# cert-manager
cert_manager_chart_version = "v1.14.0"

# Cluster Autoscaler
cluster_autoscaler_chart_version = "9.36.0"
