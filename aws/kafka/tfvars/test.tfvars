# =============================================================================
# Test Environment - Production-like HA Configuration
# =============================================================================

# 3 controllers and 3 brokers (HA)
kafka_controller_replicas = 3
kafka_broker_replicas     = 3

# Production-like Resources
kafka_controller_resources = {
  requests = {
    cpu    = "500m"
    memory = "1Gi"
  }
  limits = {
    cpu    = "1000m"
    memory = "2Gi"
  }
}

kafka_broker_resources = {
  requests = {
    cpu    = "2000m"
    memory = "8Gi"
  }
  limits = {
    cpu    = "4000m"
    memory = "16Gi"
  }
}

# Production heap for brokers
kafka_broker_heap_opts = "-Xms4096m -Xmx4096m"

# Production storage
kafka_controller_storage_size = "8Gi"
kafka_broker_storage_size     = "100Gi"

# Standard retention
kafka_log_retention_hours = 168

# HA partition/replica settings
kafka_num_partitions      = 6
kafka_default_replication_factor = 3

# Wait for deployment
kafka_wait_for_deployment = true
