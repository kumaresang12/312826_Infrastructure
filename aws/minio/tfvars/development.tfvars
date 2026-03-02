# =============================================================================
# MinIO Development Environment Configuration
# =============================================================================
# Resources suitable for development workloads.
# =============================================================================

# Deployment Mode - Standalone for development
minio_mode     = "standalone"
minio_replicas = 1

# Storage Configuration
minio_storage_size  = "20Gi"
minio_storage_class = ""  # Use default storage class

# Resource Configuration
minio_requests_memory = "512Mi"
minio_requests_cpu    = "250m"
minio_limits_memory   = "1Gi"
minio_limits_cpu      = "500m"

# ALB Integration - Enable Console access for development
enable_alb_integration = true
expose_minio_api       = false  # Only Console, not API
