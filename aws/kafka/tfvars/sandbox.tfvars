# =============================================================================
# Sandbox Environment - Minimal Configuration
# =============================================================================

# Single broker and zookeeper for cost optimization
kafka_broker_replicas    = 1
kafka_zookeeper_replicas = 1

# Minimal Resources for Broker
kafka_broker_resources = {
  requests = {
    cpu    = "500m"
    memory = "2Gi"
  }
  limits = {
    cpu    = "1000m"
    memory = "4Gi"
  }
}

# Minimal Resources for Zookeeper
kafka_zookeeper_resources = {
  requests = {
    cpu    = "250m"
    memory = "512Mi"
  }
  limits = {
    cpu    = "500m"
    memory = "1Gi"
  }
}

# Smaller heap for brokers
kafka_broker_heap_opts = "-Xms2048m -Xmx2048m"

# Smaller storage
kafka_broker_storage_size    = "20Gi"
kafka_zookeeper_storage_size = "4Gi"

# Shorter retention for cost savings
kafka_log_retention_hours = 24

# Single partition/replica for testing
kafka_num_partitions             = 1
kafka_default_replication_factor = 1

# Don't wait for deployment to speed up testing
kafka_wait_for_deployment = false
