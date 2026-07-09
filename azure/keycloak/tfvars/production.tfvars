# =============================================================================
# Keycloak Module - production profile
# =============================================================================
environment_type = "production"

keycloak_replicas       = 2
keycloak_cpu_request    = "1"
keycloak_cpu_limit      = "4"
keycloak_memory_request = "2Gi"
keycloak_memory_limit   = "4Gi"
keycloak_log_level      = "INFO"
