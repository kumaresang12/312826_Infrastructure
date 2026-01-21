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
eks_instance_types = ["t3.medium"]
eks_desired_size   = 1
eks_max_size       = 2
eks_min_size       = 1
eks_disk_size      = 50
eks_capacity_type  = "ON_DEMAND"
ami_type           = "AL2023_x86_64_STANDARD"

# EKS Node Group labels
eks_kubernetes_labels = {
  "nodeclass" = "sandbox"
}

# =============================================================================
# Aurora Configuration - Minimal for sandbox
# =============================================================================

aurora_enable          = true
aurora_engine_version  = "16.6"
aurora_instance_class  = "db.t4g.medium"

# Aurora security and snapshot settings - relaxed for sandbox
aurora_deletion_protection        = false
aurora_skip_final_snapshot        = true
aurora_apply_immediately          = true
aurora_monitoring_interval        = 60
aurora_performance_insights_enabled = true
aurora_performance_insights_retention_period = 7

# Serverless v2 - disabled for sandbox (use fixed instance instead)
aurora_use_serverless_v2 = false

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
enable_cluster_autoscaler           = true

# Cluster Autoscaler image tag (should match Kubernetes version)
cluster_autoscaler_image_tag = "v1.32.0"

# ExternalDNS configuration (disabled in sandbox)
external_dns_domain_filters = []

# cert-manager configuration
cert_manager_email           = ""
cert_manager_enable_route53  = false
