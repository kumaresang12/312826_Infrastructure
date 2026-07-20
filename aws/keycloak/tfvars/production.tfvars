# =============================================================================
# Keycloak Production Environment Configuration
# =============================================================================
# Configuration for production environments.
# =============================================================================

# Environment Type
environment_type = "production"

# Keycloak Replicas - 2 replicas for cross-AZ resilience
keycloak_replicas = 2

# Resource Configuration - Overprovisioned (r6i.2xlarge = 8 vCPU / 64 GiB)
keycloak_cpu_request    = "1"
keycloak_cpu_limit      = "2"
keycloak_memory_request = "4Gi"
keycloak_memory_limit   = "16Gi"

# Health Check - Relaxed for production
keycloak_health_check_interval = 30
keycloak_health_check_timeout  = 10

# Logging - More verbose for production
keycloak_log_level = "DEBUG"
