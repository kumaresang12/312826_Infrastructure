# =============================================================================
# Performance Environment - High-Throughput Configuration
# =============================================================================

# 5 brokers and 3 zookeepers for high throughput
kafka_broker_replicas    = 5
kafka_zookeeper_replicas = 3

# High-Performance Resources for Brokers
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

# High-Performance Resources for Zookeeper
kafka_zookeeper_resources = {
  requests = {
    cpu    = "1000m"
    memory = "2Gi"
  }
  limits = {
    cpu    = "2000m"
    memory = "4Gi"
  }
}

# Large heap for brokers
kafka_broker_heap_opts = "-Xms8192m -Xmx8192m"

# Large storage
kafka_broker_storage_size    = "200Gi"
kafka_zookeeper_storage_size = "16Gi"

# Longer retention
kafka_log_retention_hours = 336

# High-throughput partition/replica settings
kafka_num_partitions             = 12
kafka_default_replication_factor = 3

# Wait for deployment
kafka_wait_for_deployment = true
