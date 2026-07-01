# =============================================================================
# OPA Performance Environment Configuration
# =============================================================================
# Configuration for performance environments.
# Pre-production configuration nearby production settings.
# =============================================================================

# Environment type identifier
environment_type = "performance"

# =============================================================================
# OPA Configuration - Performance specific
# =============================================================================

# Faster sync for performance (30 seconds)
opa_sync_interval_seconds = 30

# Mirrors production retention to catch lifecycle-related issues pre-prod
opa_s3_noncurrent_version_days = 30

# Balanced — fast enough for perf testing, cost-controlled vs 5s
opa_persist_interval_seconds = 10

# Resource Configuration - Right-sized per devops-rightsizing-recommendations.md
opa_requests_cpu    = "250m"
opa_requests_memory = "512Mi"
opa_limits_cpu      = "500m"
opa_limits_memory   = "1024Mi"
