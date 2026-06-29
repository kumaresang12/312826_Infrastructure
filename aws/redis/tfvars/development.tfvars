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
    memory = "250Mi"
    cpu    = "250m"
  }
  limits = {
    memory = "512Mi"
    cpu    = "250m"
  }
}

# Redis Memory Limit - Higher for development
redis_maxmemory = "512mb"

# Persistence - AOF enabled
redis_appendonly  = true
redis_appendfsync = "everysec"
