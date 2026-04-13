# =============================================================================
# Redis Performance/Staging Environment Configuration
# =============================================================================
# Pre-production configuration similar to production settings.
# =============================================================================

# Storage Configuration - Production-like
redis_persistence_size = "20Gi"

# Resource Configuration - Overprovisioned (r6i.2xlarge = 8 vCPU / 64 GiB)
redis_master_resources = {
  requests = {
    memory = "1Gi"
    cpu    = "500m"
  }
  limits = {
    memory = "16Gi"
    cpu    = "1"
  }
}

# Redis Memory Limit - High for performance testing
redis_maxmemory = "12gb"

# Persistence - AOF with high durability
redis_appendonly  = true
redis_appendfsync = "everysec"
