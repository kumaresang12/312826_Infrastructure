# =============================================================================
# OPA Sandbox/Development Environment Configuration
# =============================================================================
# Configuration for performance environments.
# Pre-production configuration nearby production settings.
# =============================================================================

# Environment type identifier
environment_type = "development"

# =============================================================================
# OPA Configuration - Development specific
# =============================================================================

# Faster sync for development (30 seconds)
opa_sync_interval_seconds = 30

# Resource Configuration - Right-sized per devops-rightsizing-recommendations.md
opa_requests_cpu    = "50m"
opa_requests_memory = "320Mi"
opa_limits_cpu      = "100m"
opa_limits_memory   = "384Mi"
