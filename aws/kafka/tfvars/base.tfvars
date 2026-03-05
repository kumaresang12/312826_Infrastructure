# =============================================================================
# Base Configuration for Kafka (Strimzi with KRaft)
# =============================================================================
# Shared configuration across all environments
# Environment-specific settings in separate tfvars files
# =============================================================================

# Strimzi Operator
strimzi_operator_version = "0.43.0"
kafka_cluster_name       = "kafka-cluster"
kafka_version            = "3.8.0"
kafka_metadata_version   = "3.8-IV0"

# Kafka Namespace
kafka_namespace  = "kafka"
create_namespace = true
managed_by       = "opentofu"

# Storage
kafka_storage_class = "gp3-encrypted"

# Service
kafka_service_type = "ClusterIP"
kafka_service_port = 9092

# Metrics
kafka_metrics_enabled = true
