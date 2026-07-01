# =============================================================================
# OPA Sandbox/Development Environment Configuration
# =============================================================================
# Minimal resources for development and testing.
# Prioritizes cost savings over high availability.
# =============================================================================

# Environment type identifier
environment_type = "sandbox"

# =============================================================================
# OPA Configuration - Sandbox specific
# =============================================================================

# Faster sync for development (30 seconds)
opa_sync_interval_seconds = 30

# Short retention — sandbox is ephemeral and cost-sensitive
opa_s3_noncurrent_version_days = 7

# Fast snapshot for quick feedback in sandbox
opa_persist_interval_seconds = 5

# Resource Configuration - Right-sized per devops-rightsizing-recommendations.md
opa_requests_cpu    = "50m"
opa_requests_memory = "320Mi"
opa_limits_cpu      = "100m"
opa_limits_memory   = "384Mi"
