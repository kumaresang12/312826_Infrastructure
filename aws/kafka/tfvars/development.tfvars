# =============================================================================
# Development Environment - Moderate Configuration
# =============================================================================

# 2 controllers and 2 brokers
kafka_controller_replicas = 2
kafka_broker_replicas     = 2

# Moderate Resources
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
    cpu    = "1000m"
    memory = "4Gi"
  }
  limits = {
    cpu    = "2000m"
    memory = "8Gi"
  }
}

# Moderate heap for brokers
kafka_broker_heap_opts = "-Xms3072m -Xmx3072m"

# Medium storage
kafka_controller_storage_size = "8Gi"
kafka_broker_storage_size     = "50Gi"

# Standard retention
kafka_log_retention_hours = 72

# Development partition/replica settings
kafka_num_partitions      = 3
kafka_default_replication_factor = 2

# Wait for deployment in dev
kafka_wait_for_deployment = true
