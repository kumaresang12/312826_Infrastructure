# =============================================================================
# EKS Performance Environment Configuration
# =============================================================================
# Configuration for performance/load testing environments.
# Similar to production with high availability and proper resource allocation.
# =============================================================================

# Environment type
environment_type = "performance"

# =============================================================================
# EKS Node Configuration - Production sizing for performance testing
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
  "nodeclass" = "performance"
}

# EKS API endpoint access - Private only in performance
eks_endpoint_private_access = true
eks_endpoint_public_access  = false

# =============================================================================
# EFS Configuration
# =============================================================================

efs_enable = true

# =============================================================================
# Helm Add-ons - Enable all for performance
# =============================================================================

enable_aws_load_balancer_controller = true
enable_external_dns                 = true
enable_cert_manager                 = true
enable_cluster_autoscaler           = true
enable_metrics_server               = true

# Cluster Autoscaler image tag (should match Kubernetes version)
cluster_autoscaler_image_tag = "v1.34.0"

# ExternalDNS configuration
external_dns_domain_filters = []  # Add your domain(s) here

# cert-manager configuration
cert_manager_email           = ""  # Add your email for Let's Encrypt notifications
cert_manager_enable_route53  = true

# =============================================================================
# ALB Configuration
# =============================================================================

# Enable deletion protection for ALB in performance
alb_enable_deletion_protection = true

# Enable access logs for ALB in performance
# S3 bucket is automatically created: {environment}-{client_id}-alb-logs-s3
alb_enable_access_logs   = true
alb_access_logs_prefix   = "alb-logs"

# =============================================================================
# Prisma Cloud Defender Configuration
# =============================================================================

enable_prisma_defender = true
