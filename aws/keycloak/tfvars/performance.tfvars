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
keycloak_cpu_request    = "250m"
keycloak_cpu_limit      = "1"
keycloak_memory_request = "512Mi"
keycloak_memory_limit   = "1Gi"

# Health Check - Relaxed for performance
keycloak_health_check_interval = 30
keycloak_health_check_timeout  = 10

# Logging - More verbose for performance
keycloak_log_level = "DEBUG"

enable_granular_env_access = true