# =============================================================================
# Performance Environment - High-Throughput Configuration
# =============================================================================

# 3 controllers and 5 brokers for high throughput
kafka_controller_replica_count = 3
kafka_broker_replica_count     = 5

# High-Performance Resources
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

# Large heap for brokers
kafka_heap_opts = "-Xms8192m -Xmx8192m"

# Large storage
kafka_controller_persistence_size = "16Gi"
kafka_broker_persistence_size     = "200Gi"

# Longer retention
kafka_log_retention_hours = 336

# High-throughput partition/replica settings
kafka_num_partitions      = 12
kafka_default_replication_factor = 3
kafka_min_insync_replicas = 2

# Wait for deployment
kafka_wait_for_deployment = true
