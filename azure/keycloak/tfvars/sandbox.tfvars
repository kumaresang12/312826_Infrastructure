# =============================================================================
# Keycloak Module - sandbox profile
# =============================================================================
environment_type = "sandbox"

keycloak_replicas       = 1
keycloak_cpu_request    = "500m"
keycloak_cpu_limit      = "2"
keycloak_memory_request = "1Gi"
keycloak_memory_limit   = "2Gi"
keycloak_log_level      = "INFO"
