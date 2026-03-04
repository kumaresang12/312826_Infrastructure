# =============================================================================
# Redis Performance/Staging Environment Configuration
# =============================================================================
# Pre-production configuration similar to production settings.
# =============================================================================

# Architecture - Replication for staging
redis_architecture  = "replication"
redis_replica_count = 2

# Storage Configuration - Production-like
redis_persistence_size = "20Gi"

# Resource Configuration - Production-grade
redis_master_resources = {
  requests = {
    memory = "512Mi"
    cpu    = "500m"
  }
  limits = {
    memory = "2Gi"
    cpu    = "2000m"
  }
}

redis_replica_resources = {
  requests = {
    memory = "512Mi"
    cpu    = "500m"
  }
  limits = {
    memory = "2Gi"
    cpu    = "2000m"
  }
}

# Redis Memory Limit - Higher for performance testing
redis_maxmemory = "1gb"

# Persistence - AOF with high durability
redis_appendonly  = true
redis_appendfsync = "everysec"

# Metrics - Enable for monitoring
redis_metrics_enabled = true
