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

# Slightly longer than dev/sandbox to allow post-test audit of data state
opa_s3_noncurrent_version_days = 14

# Fast snapshot to capture state changes during test runs
opa_persist_interval_seconds = 5

# Resource Configuration - Right-sized per devops-rightsizing-recommendations.md
opa_requests_cpu    = "50m"
opa_requests_memory = "320Mi"
opa_limits_cpu      = "100m"
opa_limits_memory   = "384Mi"
