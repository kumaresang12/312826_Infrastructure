# =============================================================================
# Keycloak Sandbox/Development Environment Configuration
# =============================================================================
# Minimal resources for development and testing.
# Prioritizes cost savings over high availability.
# =============================================================================

# Environment Type
environment_type = "sandbox"

# Keycloak Replicas - Single replica for dev/sandbox
keycloak_replicas = 1

# Resource Configuration - Minimal for sandbox
keycloak_cpu_request    = "250m"
keycloak_cpu_limit      = "1"
keycloak_memory_request = "512Mi"
keycloak_memory_limit   = "1Gi"

# Health Check - Relaxed for sandbox
keycloak_health_check_interval = 30
keycloak_health_check_timeout  = 10

# Logging - More verbose for development
keycloak_log_level = "DEBUG"

enable_granular_env_access = false
