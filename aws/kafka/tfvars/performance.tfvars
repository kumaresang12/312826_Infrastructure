# =============================================================================
# Performance Environment - High-Throughput Configuration (KRaft Mode)
# =============================================================================

# 5 brokers for high throughput
kafka_broker_replicas = 5
# Overprovisioned: r6i.2xlarge nodes (8 vCPU / 64 GiB) — let brokers breathe
kafka_broker_resources = {
  requests = {
    cpu    = "2000m"
    memory = "16Gi"
  }
  limits = {
    cpu    = "2000m"
    memory = "48Gi"
  }
}

# Large heap for brokers
kafka_broker_heap_min = "8192m"
kafka_broker_heap_max = "8192m"

# Large storage
kafka_broker_storage_size = "200Gi"

# Longer retention
kafka_log_retention_hours = 336

# High-throughput partition/replica settings
kafka_num_partitions                              = 12
kafka_default_replication_factor                  = 3
kafka_min_insync_replicas                         = 2
kafka_offsets_topic_replication_factor            = 3
kafka_transaction_state_log_replication_factor    = 3
kafka_transaction_state_log_min_isr               = 2

# Wait for deployment
kafka_wait_for_deployment = true

# Strimzi Operator - Overprovisioned
strimzi_operator_resources = {
  requests = {
    cpu    = "250m"
    memory = "1Gi"
  }
  limits = {
    cpu    = "500m"
    memory = "2Gi"
  }
}

# Topic Operator - Overprovisioned
kafka_topic_operator_resources = {
  requests = {
    cpu    = "250m"
    memory = "1Gi"
  }
  limits = {
    cpu    = "500m"
    memory = "2Gi"
  }
}
