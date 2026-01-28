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
