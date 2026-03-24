# =============================================================================
# Test Environment - Production-like HA Configuration (KRaft Mode)
# =============================================================================

# 3 brokers (HA)
kafka_broker_replicas = 3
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
kafka_broker_heap_min = "4096m"
kafka_broker_heap_max = "4096m"

# Production storage
kafka_broker_storage_size = "100Gi"

# Standard retention
kafka_log_retention_hours = 168

# HA partition/replica settings
kafka_num_partitions                              = 6
kafka_default_replication_factor                  = 3
kafka_min_insync_replicas                         = 2
kafka_offsets_topic_replication_factor            = 3
kafka_transaction_state_log_replication_factor    = 3
kafka_transaction_state_log_min_isr               = 2

# Wait for deployment
kafka_wait_for_deployment = true
