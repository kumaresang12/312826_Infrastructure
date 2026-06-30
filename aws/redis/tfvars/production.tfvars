# =============================================================================
# Redis Production Environment Configuration
# =============================================================================

# Self-hosted Redis Resources
redis_persistence_size = "10Gi"

redis_master_resources = {
  requests = {
    memory = "14Gi"
    cpu    = "500m"
  }
  limits = {
    memory = "16Gi"
    cpu    = "1"
  }
}

redis_maxmemory = "12gb"
redis_appendonly  = true
redis_appendfsync = "everysec"

# =============================================================================
# Managed Redis (ElastiCache Serverless) - Production
# =============================================================================
elasticache_data_storage_max   = 15
elasticache_ecpu_max           = 15000
elasticache_snapshot_retention = 7
