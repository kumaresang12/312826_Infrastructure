# =============================================================================
# Redis Development Environment Configuration
# =============================================================================
# Resources suitable for development workloads.
# =============================================================================

# Architecture - Standalone for development
redis_architecture = "standalone"

# Storage Configuration
redis_persistence_size = "10Gi"

# Resource Configuration - Development workload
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

# Redis Memory Limit - Higher for development
redis_maxmemory = "512mb"

# Persistence - AOF enabled
redis_appendonly  = true
redis_appendfsync = "everysec"

# Metrics - Optional for development
redis_metrics_enabled = false
