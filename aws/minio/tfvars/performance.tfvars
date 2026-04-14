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

# Resource Configuration - Right-sized per devops-rightsizing-recommendations.md
minio_requests_memory = "512Mi"
minio_requests_cpu    = "10m"
minio_limits_memory   = "704Mi"
minio_limits_cpu      = "100m"

# ALB Integration - Enable Console access
enable_alb_integration = true
