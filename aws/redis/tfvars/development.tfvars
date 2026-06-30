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

# =============================================================================
# Managed Redis (ElastiCache Serverless) - Development
# =============================================================================
elasticache_data_storage_max = 2
elasticache_ecpu_max         = 2000
elasticache_snapshot_retention = 3