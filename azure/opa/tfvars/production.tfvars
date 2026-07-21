# =============================================================================
# OPA Module - production profile
# =============================================================================
environment_type = "production"

# Slower, steadier bundle sync in production (60 seconds).
opa_sync_interval_seconds = 60

# Resource Configuration
opa_requests_cpu    = "100m"
opa_requests_memory = "512Mi"
opa_limits_cpu      = "500m"
opa_limits_memory   = "1Gi"

# Zone-redundant storage for the bundle in production.
storage_account_replication_type = "ZRS"
