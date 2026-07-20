# =============================================================================
# OPA Sandbox/Development Environment Configuration
# =============================================================================
# Minimal resources for development and testing.
# Prioritizes cost savings over high availability.
# =============================================================================

# Environment type identifier
environment_type = "test"

# =============================================================================
# OPA Configuration - Test specific
# =============================================================================

# Faster sync for development and test (30 seconds)
opa_sync_interval_seconds = 30

# Resource Configuration - Right-sized per devops-rightsizing-recommendations.md
opa_requests_cpu    = "50m"
opa_requests_memory = "320Mi"
opa_limits_cpu      = "100m"
opa_limits_memory   = "384Mi"

# High Availability - single replica for test
opa_replicas = 1