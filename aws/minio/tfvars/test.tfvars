# =============================================================================
# MinIO Test Environment Configuration
# =============================================================================
# Resources suitable for testing workloads.
# =============================================================================

# Deployment Mode - Standalone for test
minio_mode     = "standalone"
minio_replicas = 1

# Storage Configuration
minio_storage_size  = "20Gi"
minio_storage_class = ""  # Use default storage class

# Resource Configuration - Right-sized per devops-rightsizing-recommendations.md
minio_requests_memory = "512Mi"
minio_requests_cpu    = "10m"
minio_limits_memory   = "704Mi"
minio_limits_cpu      = "100m"

# ALB Integration - Enable Console access for test
enable_alb_integration = true
