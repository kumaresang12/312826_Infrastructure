# =============================================================================
# Redis Performance Environment Configuration
# =============================================================================
# Configuration for performance environments.
# Pre-production configuration nearby production settings.
# =============================================================================

# Storage Configuration
redis_persistence_size = "10Gi"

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

# Redis Memory Limit - Higher for performance
redis_maxmemory = "512mb"

# Persistence - AOF enabled
redis_appendonly  = true
redis_appendfsync = "everysec"
