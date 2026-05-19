# =============================================================================
# EKS Sandbox/Development Environment Configuration
# =============================================================================
# Minimal resources for development and testing.
# Prioritizes cost savings over high availability.
# =============================================================================

# Environment type
environment_type = "sandbox"

# =============================================================================
# EKS Node Configuration - Minimal for sandbox
# =============================================================================

kubernetes_version = "1.34"
eks_instance_types = ["r6i.2xlarge"]
eks_desired_size   = 2
eks_max_size       = 4
eks_min_size       = 2
eks_disk_size      = 50
eks_capacity_type  = "ON_DEMAND"
ami_type           = "AL2023_x86_64_STANDARD"

# EKS Node Group labels
eks_kubernetes_labels = {
  "nodeclass" = "sandbox"
}

# =============================================================================
# EKS Milvus Dedicated Node Group
# =============================================================================

# =============================================================================
# EKS Milvus Dedicated Node Group
# Sizing: see docs/milvus-sizing.md
# =============================================================================

eks_enable_milvus_node_group = true
eks_milvus_instance_types    = ["r6i.4xlarge"]
eks_milvus_disk_size         = 500
eks_milvus_desired_size      = 3
eks_milvus_max_size          = 3
eks_milvus_min_size          = 3

# =============================================================================
# EFS Configuration
# =============================================================================

efs_enable = true

# =============================================================================
# Helm Add-ons - Enable essential ones for sandbox
# =============================================================================

enable_aws_load_balancer_controller = true
enable_external_dns                 = false
enable_cert_manager                 = true
enable_cluster_autoscaler           = false
enable_metrics_server               = true

# Cluster Autoscaler image tag (should match Kubernetes version)
cluster_autoscaler_image_tag = "v1.34.0"

# ExternalDNS configuration (disabled in sandbox)
external_dns_domain_filters = []

# cert-manager configuration
cert_manager_email          = ""
cert_manager_enable_route53 = false

# =============================================================================
# ALB Configuration
# =============================================================================

# Disable deletion protection for ALB in sandbox
alb_enable_deletion_protection = false

# Disable access logs for ALB in sandbox
alb_enable_access_logs = false

# =============================================================================
# Prisma Cloud Defender Configuration
# =============================================================================

enable_prisma_defender = true
enable_dynatrace       = false
enable_dynakube        = false

# =============================================================================
# CloudWatch Observability
# =============================================================================

eks_enable_cloudwatch_observability = true