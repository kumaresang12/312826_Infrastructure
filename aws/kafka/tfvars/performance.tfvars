# =============================================================================
# Configuration for performance environments.
# Pre-production configuration nearby production settings.
# =============================================================================

environment_type = "performance"
# 2 brokers
kafka_broker_replicas = 5

# 2-broker setup: replication factor 2, min.isr 1 (isr=2 would block on single failure)
kafka_default_replication_factor                  = 2
kafka_min_insync_replicas                         = 1
kafka_offsets_topic_replication_factor            = 2
kafka_transaction_state_log_replication_factor    = 2
kafka_transaction_state_log_min_isr               = 1
kafka_broker_resources = {
  requests = {
    cpu    = "2000m"
    memory = "16Gi"
  }
  limits = {
    cpu    = "4000m"
    memory = "48Gi"
  }
}

# Moderate heap for brokers
kafka_broker_heap_min = "3072m"
kafka_broker_heap_max = "3072m"

# Medium storage
kafka_broker_storage_size = "50Gi"

# Standard retention
kafka_log_retention_hours = 72

# Development partition/replica settings
kafka_num_partitions             = 3

# Wait for deployment in dev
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
