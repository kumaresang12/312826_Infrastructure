# =============================================================================
# OPA Performance Environment Configuration
# =============================================================================
# Performance-focused settings with enhanced stability.
# Prioritizes throughput and responsiveness under load.
# =============================================================================

# Environment type identifier
environment_type = "performance"

# =============================================================================
# OPA Configuration - Performance specific
# =============================================================================

# Standard sync interval for performance environment (60 seconds)
opa_sync_interval_seconds = 60

# Resource Configuration - Right-sized per devops-rightsizing-recommendations.md
opa_requests_cpu    = "50m"
opa_requests_memory = "320Mi"
opa_limits_cpu      = "100m"
opa_limits_memory   = "384Mi"
