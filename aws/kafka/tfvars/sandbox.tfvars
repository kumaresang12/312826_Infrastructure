# =============================================================================
# Sandbox Environment - Minimal Configuration (KRaft Mode)
# =============================================================================

# Single broker for cost optimization
kafka_broker_replicas = 1

# Single-broker: internal topics cannot be replicated
kafka_default_replication_factor                  = 1
kafka_min_insync_replicas                         = 1
kafka_offsets_topic_replication_factor            = 1
kafka_transaction_state_log_replication_factor    = 1
kafka_transaction_state_log_min_isr               = 1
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
kafka_broker_heap_min = "2048m"
kafka_broker_heap_max = "2048m"

# Smaller storage
kafka_broker_storage_size = "20Gi"

# Shorter retention for cost savings
kafka_log_retention_hours = 24

# Single partition/replica for testing
kafka_num_partitions             = 1

# Don't wait for deployment to speed up testing
kafka_wait_for_deployment = false
