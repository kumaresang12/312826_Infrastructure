# =============================================================================
# EKS Test Environment Configuration
# =============================================================================
# Configuration for test/QA environments.
# Similar to sandbox with settings optimized for testing workflows.
# =============================================================================

# Environment type
environment_type = "test"

# =============================================================================
# EKS Node Configuration - Minimal for test
# =============================================================================

kubernetes_version = "1.34"
eks_instance_types = ["r6i.2xlarge"]
eks_desired_size   = 2
eks_max_size       = 6
eks_min_size       = 2
eks_disk_size      = 50
eks_capacity_type  = "ON_DEMAND"
ami_type           = "AL2023_x86_64_STANDARD"

# EKS Node Group labels
eks_kubernetes_labels = {
  "nodeclass" = "test"
}

# =============================================================================
# EFS Configuration
# =============================================================================

efs_enable = true

# =============================================================================
# Helm Add-ons - Enable essential ones for test
# =============================================================================

enable_aws_load_balancer_controller = true
enable_external_dns                 = false
enable_cert_manager                 = true
enable_cluster_autoscaler           = false
enable_metrics_server               = true

# Cluster Autoscaler image tag (should match Kubernetes version)
cluster_autoscaler_image_tag = "v1.34.0"

# ExternalDNS configuration (disabled in test)
external_dns_domain_filters = []

# cert-manager configuration
cert_manager_email          = ""
cert_manager_enable_route53 = false

# =============================================================================
# ALB Configuration
# =============================================================================

# Disable deletion protection for ALB in test
alb_enable_deletion_protection = false

# Disable access logs for ALB in test
alb_enable_access_logs = false

# Enable WAF for hostname check (managed rules remain in count/monitoring mode)
alb_enable_waf = true

# =============================================================================
# Prisma Cloud Defender Configuration
# =============================================================================

enable_prisma_defender = true

# =============================================================================
# CloudWatch Observability
# =============================================================================

eks_enable_cloudwatch_observability = true
