# =============================================================================
# Redis Test Environment Configuration
# =============================================================================
# Resources suitable for testing and QA workloads.
# =============================================================================

# Architecture - Standalone for test
redis_architecture = "standalone"

# Storage Configuration
redis_persistence_size = "10Gi"

# Resource Configuration - Test workload
redis_master_resources = {
  requests = {
    memory = "256Mi"
    cpu    = "200m"
  }
  limits = {
    memory = "1Gi"
    cpu    = "1000m"
  }
}

# Redis Memory Limit
redis_maxmemory = "512mb"

# Persistence - AOF enabled
redis_appendonly  = true
redis_appendfsync = "everysec"

# Metrics - Disabled for testing
redis_metrics_enabled = false
