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

# Resource Configuration - Right-sized per devops-rightsizing-recommendations.md
opa_requests_cpu    = "50m"
opa_requests_memory = "320Mi"
opa_limits_cpu      = "100m"
opa_limits_memory   = "384Mi"

# High Availability - 2 replicas for cross-AZ resilience
opa_replicas = 2