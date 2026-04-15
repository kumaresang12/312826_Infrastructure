# =============================================================================
# Redis Development Environment Configuration
# =============================================================================
# Resources suitable for development workloads.
# =============================================================================

# Storage Configuration
redis_persistence_size = "10Gi"

# Resource Configuration - Right-sized per devops-rightsizing-recommendations.md
redis_master_resources = {
  requests = {
    memory = "64Mi"
    cpu    = "50m"
  }
  limits = {
    memory = "64Mi"
    cpu    = "50m"
  }
}

# Redis Memory Limit - Higher for development
redis_maxmemory = "512mb"

# Persistence - AOF enabled
redis_appendonly  = true
redis_appendfsync = "everysec"
