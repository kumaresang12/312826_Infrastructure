# =============================================================================
# Redis Production Environment Configuration
# =============================================================================
# High availability configuration for production workloads.
# =============================================================================

# Architecture - Replication for HA
redis_architecture  = "replication"
redis_replica_count = 2

# Storage Configuration - Production-grade
redis_persistence_size = "50Gi"

# Resource Configuration - Production-grade (enhanced from project manifests)
redis_master_resources = {
  requests = {
    memory = "1Gi"
    cpu    = "1000m"
  }
  limits = {
    memory = "4Gi"
    cpu    = "2000m"
  }
}

redis_replica_resources = {
  requests = {
    memory = "1Gi"
    cpu    = "1000m"
  }
  limits = {
    memory = "4Gi"
    cpu    = "2000m"
  }
}

# Redis Memory Limit - Production-grade
redis_maxmemory = "2gb"

# Persistence - AOF with high durability
redis_appendonly  = true
redis_appendfsync = "everysec"

# Metrics - Enable for production monitoring
redis_metrics_enabled = true

# Network Policy - Strictly enforced in production
redis_network_policy_enabled = true
redis_custom_network_policy  = true
