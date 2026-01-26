# =============================================================================
# Keycloak Production Environment Configuration
# =============================================================================
# High availability configuration with proper resource allocation.
# Prioritizes reliability and performance.
# =============================================================================

# Environment Type
environment_type = "production"

# Keycloak Replicas - Multiple replicas for HA
keycloak_replicas = 3

# Resource Configuration - Production sizing
keycloak_cpu_request    = "1"
keycloak_cpu_limit      = "4"
keycloak_memory_request = "2Gi"
keycloak_memory_limit   = "4Gi"

# Health Check - Stricter for production
keycloak_health_check_interval = 15
keycloak_health_check_timeout  = 5

# Logging - Less verbose for production
keycloak_log_level = "INFO"
