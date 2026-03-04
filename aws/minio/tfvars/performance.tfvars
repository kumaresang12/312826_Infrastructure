# =============================================================================
# MinIO Performance Environment Configuration
# =============================================================================
# Higher resources for performance testing.
# =============================================================================

# Deployment Mode - Distributed for performance testing
minio_mode     = "distributed"
minio_replicas = 4  # Minimum for distributed mode

# Storage Configuration
minio_storage_size  = "100Gi"
minio_storage_class = ""  # Use default storage class

# Resource Configuration - Higher for performance testing
minio_requests_memory = "2Gi"
minio_requests_cpu    = "1"
minio_limits_memory   = "4Gi"
minio_limits_cpu      = "2"

# ALB Integration - Enable Console and API access
enable_alb_integration = true
expose_minio_api       = true  # Enable API for performance testing
