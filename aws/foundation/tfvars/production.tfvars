# =============================================================================
# EKS Production Environment Configuration
# =============================================================================
# High availability configuration with proper resource allocation.
# Prioritizes reliability and performance.
# =============================================================================

# Environment type
environment_type = "production"

# =============================================================================
# EKS Node Configuration - Production sizing
# =============================================================================

kubernetes_version = "1.34"
eks_instance_types = ["r6i.2xlarge"]
eks_desired_size   = 3
eks_max_size       = 10
eks_min_size       = 2
eks_disk_size      = 100
eks_capacity_type  = "ON_DEMAND"
ami_type           = "AL2023_x86_64_STANDARD"

# EKS Node Group labels
eks_kubernetes_labels = {
  "nodeclass" = "production"
}

# EKS API endpoint access - Private only in production
eks_endpoint_private_access = true
eks_endpoint_public_access  = false

# =============================================================================
# EFS Configuration
# =============================================================================

efs_enable = true

# =============================================================================
# Helm Add-ons - Enable all for production
# =============================================================================

enable_aws_load_balancer_controller = true
enable_external_dns                 = true
enable_cert_manager                 = true
enable_cluster_autoscaler           = true

# Cluster Autoscaler image tag (should match Kubernetes version)
cluster_autoscaler_image_tag = "v1.32.0"

# ExternalDNS configuration
external_dns_domain_filters = []  # Add your domain(s) here

# cert-manager configuration
cert_manager_email           = ""  # Add your email for Let's Encrypt notifications
cert_manager_enable_route53  = true

# =============================================================================
# ALB Configuration
# =============================================================================

# Enable deletion protection for ALB in production
alb_enable_deletion_protection = true

# Enable access logs for ALB in production
alb_enable_access_logs   = true
alb_access_logs_bucket   = ""  # TODO: Set the S3 bucket name for ALB access logs
alb_access_logs_prefix   = "alb-logs"

# =============================================================================
# GitHub OIDC Configuration
# =============================================================================
# Configure GitHub Actions OIDC authentication for CI/CD workflows.
# The IAM role ARN can be derived using:
#   arn:aws:iam::${AWS_ACCOUNT_ID}:role/github-actions-${environment}-deploy
#
# PRODUCTION SECURITY NOTES:
# - Only main branch is allowed to assume the role
# - Session duration is limited to 1 hour
# - Role is restricted to specific environment
# =============================================================================

enable_github_oidc = true

# GitHub organization and repository for OIDC trust policy
# These values restrict which GitHub workflows can assume the IAM role
# github_org  = "your-org"     # Set in environment-specific tfvars or via CLI
# github_repo = "your-repo"    # Set in environment-specific tfvars or via CLI

# Maximum session duration (1 hour for production - no extended sessions)
github_oidc_max_session_duration = 3600

# SECURITY: Restrict to main branch only for production deployments
github_oidc_allowed_branches = ["main"]

# Enable ECR access for container image operations
github_oidc_enable_ecr_access = true

# Allow only the current environment to assume the role
# github_oidc_allowed_environments = []  # Defaults to current environment_name
