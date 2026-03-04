# =============================================================================
# Sandbox Environment - Minimal Configuration
# =============================================================================

# Single controller and broker for cost optimization
kafka_controller_replicas = 1
kafka_broker_replicas     = 1

# Minimal Resources
kafka_controller_resources = {
  requests = {
    cpu    = "250m"
    memory = "512Mi"
  }
  limits = {
    cpu    = "500m"
    memory = "1Gi"
  }
}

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

# Smaller heap for brokers
kafka_broker_heap_opts = "-Xms2048m -Xmx2048m"

# Smaller storage
kafka_controller_storage_size = "4Gi"
kafka_broker_storage_size     = "20Gi"

# Shorter retention for cost savings
kafka_log_retention_hours = 24

# Single partition/replica for testing
kafka_num_partitions      = 1
kafka_default_replication_factor = 1

# Don't wait for deployment to speed up testing
kafka_wait_for_deployment = false
