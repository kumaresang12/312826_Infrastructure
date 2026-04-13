# =============================================================================
# Redis Performance/Staging Environment Configuration
# =============================================================================
# Pre-production configuration similar to production settings.
# =============================================================================

# Storage Configuration - Production-like
redis_persistence_size = "20Gi"

# Resource Configuration - Right-sized per devops-rightsizing-recommendations.md
redis_master_resources = {
  requests = {
    memory = "64Mi"
    cpu    = "25m"
  }
  limits = {
    memory = "64Mi"
    cpu    = "25m"
  }
}

# Redis Memory Limit - Higher for performance testing
redis_maxmemory = "1gb"

# Persistence - AOF with high durability
redis_appendonly  = true
redis_appendfsync = "everysec"
