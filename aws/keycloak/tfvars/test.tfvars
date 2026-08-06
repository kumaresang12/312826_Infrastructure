# =============================================================================
# Keycloak Test Environment Configuration
# =============================================================================
# Configuration for test/QA environments.
# Similar to sandbox with settings optimized for testing workflows.
# =============================================================================

# Environment Type
environment_type = "test"

# Keycloak Replicas - Single replica for test
keycloak_replicas = 1

# Resource Configuration - Minimal for test
keycloak_cpu_request    = "250m"
keycloak_cpu_limit      = "1"
keycloak_memory_request = "512Mi"
keycloak_memory_limit   = "1Gi"

# Health Check - Relaxed for test
keycloak_health_check_interval = 30
keycloak_health_check_timeout  = 10

# Logging - More verbose for test
keycloak_log_level = "DEBUG"

enable_granular_env_access = true
