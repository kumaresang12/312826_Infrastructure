# =============================================================================
# Redis Sandbox Environment Configuration
# =============================================================================
# Minimal resources for development and testing.
# =============================================================================

# Self-hosted Redis Resources
redis_persistence_size = "5Gi"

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

redis_maxmemory = "256mb"
redis_appendonly  = true
redis_appendfsync = "everysec"

# =============================================================================
# Managed Redis (ElastiCache Serverless) - Sandbox
# =============================================================================
elasticache_data_storage_max   = 1
elasticache_ecpu_max           = 1000
elasticache_snapshot_retention = 1
