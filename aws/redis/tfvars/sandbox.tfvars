# =============================================================================
# Redis Sandbox Environment Configuration
# =============================================================================
# Minimal resources for development and testing.
# Prioritizes cost savings over high availability.
# =============================================================================

# Architecture - Standalone for sandbox (no HA)
redis_architecture = "standalone"

# Storage Configuration - Minimal for sandbox (from project manifests)
redis_persistence_size = "5Gi"

# Resource Configuration - Minimal for sandbox (from project statefulset.yaml)
redis_master_resources = {
  requests = {
    memory = "128Mi"
    cpu    = "100m"
  }
  limits = {
    memory = "512Mi"
    cpu    = "500m"
  }
}

# Redis Memory Limit - Match container limits
redis_maxmemory = "256mb"

# Persistence - AOF enabled (from project configmap.yaml)
redis_appendonly  = true
redis_appendfsync = "everysec"
