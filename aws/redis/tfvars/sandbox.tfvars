# =============================================================================
# Redis Sandbox Environment Configuration
# =============================================================================
# Minimal resources for development and testing.
# Prioritizes cost savings over high availability.
# =============================================================================

# Storage Configuration - Minimal for sandbox (from project manifests)
redis_persistence_size = "5Gi"

# Resource Configuration - Right-sized per devops-rightsizing-recommendations.md
redis_master_resources = {
  requests = {
    memory = "250Mi"
    cpu    = "250m"
  }
  limits = {
    memory = "512Mi"
    cpu    = "250m"
  }
}

# Redis Memory Limit - Match container limits
redis_maxmemory = "256mb"

# Persistence - AOF enabled (from project configmap.yaml)
redis_appendonly  = true
redis_appendfsync = "everysec"
