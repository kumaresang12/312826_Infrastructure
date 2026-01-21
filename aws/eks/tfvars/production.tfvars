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
# Aurora Configuration - Production sizing
# =============================================================================

aurora_enable          = true
aurora_engine_version  = "16.6"
aurora_instance_class  = "db.r6g.large"

# Aurora security and snapshot settings - strict for production
aurora_deletion_protection        = true
aurora_skip_final_snapshot        = false
aurora_apply_immediately          = false
aurora_monitoring_interval        = 60
aurora_performance_insights_enabled = true
aurora_performance_insights_retention_period = 31

# Serverless v2 - optional for production
aurora_use_serverless_v2 = false
aurora_serverless_v2_scaling_configuration = {
  max_capacity = 4.0
  min_capacity = 1.0
}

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
