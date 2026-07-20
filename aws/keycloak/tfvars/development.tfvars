# =============================================================================
# Keycloak Development Environment Configuration
# =============================================================================
# Configuration for development environments.
# Similar to sandbox with minimal resources for development workflows.
# =============================================================================

# Environment Type
environment_type = "development"

# Keycloak Replicas - Single replica for development
keycloak_replicas = 1

# Resource Configuration - Minimal for development
keycloak_cpu_request    = "250m"
keycloak_cpu_limit      = "1"
keycloak_memory_request = "512Mi"
keycloak_memory_limit   = "1Gi"

# Health Check - Relaxed for development
keycloak_health_check_interval = 30
keycloak_health_check_timeout  = 10

# Logging - More verbose for development
keycloak_log_level = "DEBUG"

enable_granular_env_access = true
