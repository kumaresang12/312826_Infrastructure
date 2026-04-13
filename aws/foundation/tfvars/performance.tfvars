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
eks_desired_size   = 25
eks_max_size       = 50
eks_min_size       = 25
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

# =============================================================================
# NGINX Ingress Controller - Overprovisioned + HPA
# =============================================================================

nginx_ingress_replica_count    = 3
nginx_ingress_requests_cpu     = "500m"
nginx_ingress_requests_memory  = "512Mi"
nginx_ingress_limits_cpu       = "1"
nginx_ingress_limits_memory    = "4Gi"

# HPA - Auto-scale NGINX under load
nginx_ingress_hpa_enabled       = true
nginx_ingress_hpa_min_replicas  = 3
nginx_ingress_hpa_max_replicas  = 15
nginx_ingress_hpa_target_cpu    = 70
nginx_ingress_hpa_target_memory = 80

# Enable access logs for ALB in performance
# S3 bucket is automatically created: {environment}-{client_id}-alb-logs-s3
alb_enable_access_logs   = true
alb_access_logs_prefix   = "alb-logs"

# =============================================================================
# Prisma Cloud Defender Configuration
# =============================================================================

enable_prisma_defender = true
