# =============================================================================
# Keycloak Performance Environment Configuration
# =============================================================================
# Configuration for performance environments.
# Pre-production configuration nearby production settings.
# =============================================================================

# Environment Type
environment_type = "performance"

# Keycloak Replicas - Single replica for performance
keycloak_replicas = 1

# Resource Configuration - Overprovisioned (r6i.2xlarge = 8 vCPU / 64 GiB)
keycloak_cpu_request    = "1"
keycloak_cpu_limit      = "2"
keycloak_memory_request = "4Gi"
keycloak_memory_limit   = "16Gi"

# Health Check - Relaxed for performance
keycloak_health_check_interval = 30
keycloak_health_check_timeout  = 10

# Logging - More verbose for performance
keycloak_log_level = "DEBUG"
