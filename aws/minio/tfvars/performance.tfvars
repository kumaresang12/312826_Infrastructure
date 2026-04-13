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

# Resource Configuration - Overprovisioned (r6i.2xlarge = 8 vCPU / 64 GiB)
minio_requests_memory = "2Gi"
minio_requests_cpu    = "500m"
minio_limits_memory   = "16Gi"
minio_limits_cpu      = "1"

# ALB Integration - Enable Console access
enable_alb_integration = true
