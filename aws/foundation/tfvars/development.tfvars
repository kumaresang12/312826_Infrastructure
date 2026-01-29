# =============================================================================
# EKS Development Environment Configuration
# =============================================================================
# Configuration for development environments.
# Similar to sandbox with minimal resources for development workflows.
# =============================================================================

# Environment type
environment_type = "development"

# =============================================================================
# EKS Node Configuration - Minimal for development
# =============================================================================

kubernetes_version = "1.34"
eks_instance_types = ["r6i.2xlarge"]
eks_desired_size   = 1
eks_max_size       = 2
eks_min_size       = 1
eks_disk_size      = 50
eks_capacity_type  = "ON_DEMAND"
ami_type           = "AL2023_x86_64_STANDARD"

# EKS Node Group labels
eks_kubernetes_labels = {
  "nodeclass" = "development"
}

# =============================================================================
# EFS Configuration
# =============================================================================

efs_enable = true

# =============================================================================
# Helm Add-ons - Enable essential ones for development
# =============================================================================

enable_aws_load_balancer_controller = true
enable_external_dns                 = false
enable_cert_manager                 = true
enable_cluster_autoscaler           = true

# Cluster Autoscaler image tag (should match Kubernetes version)
cluster_autoscaler_image_tag = "v1.34.0"

# ExternalDNS configuration (disabled in development)
external_dns_domain_filters = []

# cert-manager configuration
cert_manager_email           = ""
cert_manager_enable_route53  = false

# =============================================================================
# ALB Configuration
# =============================================================================

# Disable deletion protection for ALB in development
alb_enable_deletion_protection = false

# Disable access logs for ALB in development
alb_enable_access_logs = false

# =============================================================================
# GitHub OIDC Configuration
# =============================================================================
# Configure GitHub Actions OIDC authentication for CI/CD workflows.
# The IAM role ARN can be derived using:
#   arn:aws:iam::${AWS_ACCOUNT_ID}:role/github-actions-${environment}-deploy
# =============================================================================

enable_github_oidc = true

# GitHub organization and repository for OIDC trust policy
# These values restrict which GitHub workflows can assume the IAM role
# github_org  = "your-org"     # Set in environment-specific tfvars or via CLI
# github_repo = "your-repo"    # Set in environment-specific tfvars or via CLI

# Maximum session duration (1 hour default, up to 12 hours)
github_oidc_max_session_duration = 3600

# Enable ECR access for container image operations
github_oidc_enable_ecr_access = true

# Allow only the current environment to assume the role
# github_oidc_allowed_environments = []  # Defaults to current environment_name
