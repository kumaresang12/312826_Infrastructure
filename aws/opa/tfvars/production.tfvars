# =============================================================================
# OPA production Environment Configuration
# =============================================================================
# Configuration for production environments.
# Pre-production configuration nearby production settings.
# =============================================================================

# Environment type identifier
environment_type = "production"

# =============================================================================
# OPA Configuration - production specific
# =============================================================================

# Faster sync for production (30 seconds)
opa_sync_interval_seconds = 30

# 90 days for compliance/audit window in production
opa_s3_noncurrent_version_days = 90

# Resource Configuration - Right-sized per devops-rightsizing-recommendations.md
opa_requests_cpu    = "50m"
opa_requests_memory = "320Mi"
opa_limits_cpu      = "100m"
opa_limits_memory   = "384Mi"
