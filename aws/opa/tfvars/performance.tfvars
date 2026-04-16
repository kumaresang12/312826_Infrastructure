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

# Resource Configuration - Right-sized per devops-rightsizing-recommendations.md
opa_requests_cpu    = "50m"
opa_requests_memory = "320Mi"
opa_limits_cpu      = "100m"
opa_limits_memory   = "384Mi"
