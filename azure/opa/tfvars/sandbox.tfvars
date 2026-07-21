# =============================================================================
# OPA Module - sandbox profile
# =============================================================================
environment_type = "sandbox"

# Faster bundle sync for development (30 seconds).
opa_sync_interval_seconds = 30

# Resource Configuration
opa_requests_cpu    = "50m"
opa_requests_memory = "320Mi"
opa_limits_cpu      = "100m"
opa_limits_memory   = "384Mi"
