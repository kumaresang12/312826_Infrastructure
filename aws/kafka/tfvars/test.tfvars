# =============================================================================
# Test Environment - Production-like HA Configuration
# =============================================================================

# 3 brokers and 3 zookeepers (HA)
kafka_broker_replicas    = 3
kafka_zookeeper_replicas = 3

# Production-like Resources for Brokers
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

# Production-like Resources for Zookeeper
kafka_zookeeper_resources = {
  requests = {
    cpu    = "500m"
    memory = "1Gi"
  }
  limits = {
    cpu    = "1000m"
    memory = "2Gi"
  }
}

# Production heap for brokers
kafka_broker_heap_opts = "-Xms4096m -Xmx4096m"

# Production storage
kafka_broker_storage_size    = "100Gi"
kafka_zookeeper_storage_size = "8Gi"

# Standard retention
kafka_log_retention_hours = 168

# HA partition/replica settings
kafka_num_partitions             = 6
kafka_default_replication_factor = 3

# Wait for deployment
kafka_wait_for_deployment = true
