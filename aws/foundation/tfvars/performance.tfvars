# =============================================================================
# EKS Performance Environment Configuration
# =============================================================================
# Configuration for performance environments.
# Pre-production configuration nearby production settings.
# =============================================================================

# Environment type
environment_type = "performance"

# =============================================================================
# EKS Node Configuration - Minimal for performance
# =============================================================================

kubernetes_version = "1.34"
eks_instance_types = ["r6i.2xlarge"]
eks_desired_size   = 11
eks_max_size       = 11
eks_min_size       = 11
eks_disk_size      = 50
eks_capacity_type  = "ON_DEMAND"
ami_type           = "AL2023_x86_64_STANDARD"

# EKS Node Group labels
eks_kubernetes_labels = {
  "nodeclass" = "performance"
}

# =============================================================================
# EFS Configuration
# =============================================================================

efs_enable = true

# =============================================================================
# Helm Add-ons - Enable essential ones for performance
# =============================================================================

enable_aws_load_balancer_controller = true
enable_external_dns                 = false
enable_cert_manager                 = true
enable_cluster_autoscaler           = false
enable_metrics_server               = true

# Cluster Autoscaler image tag (should match Kubernetes version)
cluster_autoscaler_image_tag = "v1.34.0"

# ExternalDNS configuration (disabled)
external_dns_domain_filters = []

# cert-manager configuration
cert_manager_email          = "" # Add your email for Let's Encrypt notifications
cert_manager_enable_route53 = false

# =============================================================================
# ALB Configuration
# =============================================================================

# Disable deletion protection for ALB in performance
alb_enable_deletion_protection = false

# =============================================================================
# NGINX Ingress Controller - Overprovisioned + HPA
# =============================================================================

nginx_ingress_replica_count   = 3
nginx_ingress_requests_cpu    = "500m"
nginx_ingress_requests_memory = "512Mi"
nginx_ingress_limits_cpu      = "1"
nginx_ingress_limits_memory   = "4Gi"

# HPA - Auto-scale NGINX under load
nginx_ingress_hpa_enabled       = true
nginx_ingress_hpa_min_replicas  = 3
nginx_ingress_hpa_max_replicas  = 15
nginx_ingress_hpa_target_cpu    = 70
nginx_ingress_hpa_target_memory = 80

# Enable access logs for ALB in performance
# S3 bucket is automatically created: {environment}-{client_id}-alb-logs-s3
alb_enable_access_logs = true
alb_access_logs_prefix = "alb-logs"

# =============================================================================
# Prisma Cloud Defender Configuration
# =============================================================================

enable_prisma_defender = true
enable_dynatrace       = true
enable_dynakube        = true
enable_dynatrace_s3_log_forwarder = true

# Dynatrace ActiveGate (routing + debugging)
dynatrace_activegate_resources = {
  requests_cpu    = "500m"
  requests_memory = "4Gi"
  limits_cpu      = "2000m"
  limits_memory   = "4Gi"
}
dynatrace_activegate_replicas = 3

# =============================================================================
# WAF Configuration
# =============================================================================

alb_enable_waf = true

# =============================================================================
# CloudWatch Observability
# =============================================================================

eks_enable_cloudwatch_observability = true