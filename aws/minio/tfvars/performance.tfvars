# =============================================================================
# MinIO Performance Environment Configuration
# =============================================================================
# Configuration for performance environments.
# Pre-production configuration nearby production settings.
# =============================================================================

# Deployment Mode - Standalone for performance
minio_mode     = "standalone"
minio_replicas = 1

# Storage Configuration
minio_storage_size  = "20Gi"
minio_storage_class = ""  # Use default storage class

# Resource Configuration - Overprovisioned (r6i.2xlarge = 8 vCPU / 64 GiB)
minio_requests_memory = "2Gi"
minio_requests_cpu    = "500m"
minio_limits_memory   = "16Gi"
minio_limits_cpu      = "1"

# ALB Integration - Enable Console access for performance
enable_alb_integration = true
