# =============================================================================
# Production Environment - Full HA Configuration
# =============================================================================

# 3 controllers and 3 brokers (HA)
kafka_controller_replica_count = 3
kafka_broker_replica_count     = 3

# Production Resources
kafka_controller_resources = {
  requests = {
    cpu    = "1000m"
    memory = "2Gi"
  }
  limits = {
    cpu    = "2000m"
    memory = "4Gi"
  }
}

kafka_broker_resources = {
  requests = {
    cpu    = "4000m"
    memory = "16Gi"
  }
  limits = {
    cpu    = "8000m"
    memory = "32Gi"
  }
}

# Production heap for brokers
kafka_heap_opts = "-Xms8192m -Xmx8192m"

# Production storage with room for growth
kafka_controller_persistence_size = "16Gi"
kafka_broker_persistence_size     = "200Gi"

# Production retention (7 days)
kafka_log_retention_hours = 168

# Production partition/replica settings
kafka_num_partitions      = 6
kafka_default_replication_factor = 3
kafka_min_insync_replicas = 2

# Wait for deployment
kafka_wait_for_deployment = true
