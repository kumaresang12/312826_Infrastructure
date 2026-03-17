# =============================================================================
# Production Environment - Full HA Configuration (KRaft Mode)
# =============================================================================

# 3 brokers (HA)
kafka_broker_replicas = 3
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
kafka_broker_heap_min = "8192m"
kafka_broker_heap_max = "8192m"

# Production storage with room for growth
kafka_broker_storage_size = "200Gi"

# Production retention (7 days)
kafka_log_retention_hours = 168

# Production partition/replica settings
kafka_num_partitions                              = 6
kafka_default_replication_factor                  = 3
kafka_min_insync_replicas                         = 2
kafka_offsets_topic_replication_factor            = 3
kafka_transaction_state_log_replication_factor    = 3
kafka_transaction_state_log_min_isr               = 2

# Wait for deployment
kafka_wait_for_deployment = true
