# =============================================================================
# Keycloak Performance Environment Configuration
# =============================================================================
# Configuration for performance/load testing environments.
# Similar to production with high availability and proper resource allocation.
# =============================================================================

# Environment Type
environment_type = "performance"

# Keycloak Replicas - Multiple replicas for HA
keycloak_replicas = 3

# Resource Configuration - Overprovisioned (r6i.2xlarge = 8 vCPU / 64 GiB)
keycloak_cpu_request    = "1"
keycloak_cpu_limit      = "2"
keycloak_memory_request = "4Gi"
keycloak_memory_limit   = "16Gi"

# Health Check - Stricter for performance
keycloak_health_check_interval = 15
keycloak_health_check_timeout  = 5

# Logging - Less verbose for performance
keycloak_log_level = "INFO"
