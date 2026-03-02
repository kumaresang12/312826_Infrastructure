# =============================================================================
# MinIO Production Environment Configuration
# =============================================================================
# High availability configuration for production workloads.
# =============================================================================

# Deployment Mode - Distributed for HA
minio_mode     = "distributed"
minio_replicas = 4  # Minimum for distributed mode

# Storage Configuration
minio_storage_size  = "100Gi"
minio_storage_class = ""  # Use default storage class

# Resource Configuration - Production-grade
minio_requests_memory = "2Gi"
minio_requests_cpu    = "1"
minio_limits_memory   = "4Gi"
minio_limits_cpu      = "2"

# ALB Integration - Enable Console only (API access via internal only)
enable_alb_integration = true
expose_minio_api       = false  # API should only be accessed internally in production
