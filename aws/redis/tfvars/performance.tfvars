# =============================================================================
# Redis Performance Environment Configuration
# =============================================================================
# Configuration for performance environments.
# Pre-production configuration nearby production settings.
# =============================================================================

# Storage Configuration
redis_persistence_size = "10Gi"

# Resource Configuration - Overprovisioned (r6i.2xlarge = 8 vCPU / 64 GiB)
redis_master_resources = {
  requests = {
    memory = "512Mi"
    cpu    = "250m"
  }
  limits = {
    memory = "1Gi"
    cpu    = "250m"
  }
}

# Redis Memory Limit - High for performance testing
redis_maxmemory = "1gb"

# Persistence - AOF enabled
redis_appendonly  = true
redis_appendfsync = "everysec"

# =============================================================================
# Managed Redis (ElastiCache Serverless) - Performance
# =============================================================================
elasticache_data_storage_max = 10
elasticache_ecpu_max         = 10000
elasticache_snapshot_retention = 7