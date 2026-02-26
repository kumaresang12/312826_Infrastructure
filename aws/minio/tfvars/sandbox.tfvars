# =============================================================================
# MinIO Sandbox/Development Environment Configuration
# =============================================================================
# Minimal resources for development and testing.
# Prioritizes cost savings over high availability.
# =============================================================================

# Deployment Mode - Standalone for sandbox (no HA)
minio_mode     = "standalone"
minio_replicas = 1

# Storage Configuration - Minimal for sandbox
minio_storage_size  = "10Gi"
minio_storage_class = ""  # Use default storage class

# Resource Configuration - Minimal for sandbox
minio_requests_memory = "256Mi"
minio_requests_cpu    = "100m"
minio_limits_memory   = "512Mi"
minio_limits_cpu      = "250m"

# ALB Integration - Enable Console and API access for sandbox
enable_alb_integration = true
expose_minio_api       = true  # Enable external S3-compatible API access
