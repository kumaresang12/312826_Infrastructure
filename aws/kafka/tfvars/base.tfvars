# =============================================================================
# Base Configuration for Kafka (Strimzi with KRaft)
# =============================================================================
# Shared configuration across all environments
# Environment-specific settings in separate tfvars files
# =============================================================================

# Strimzi Operator (0.51.0 required for Kubernetes 1.30-1.34 compatibility)
strimzi_operator_version = "0.51.0"
kafka_cluster_name       = "kafka-cluster"
kafka_version            = "4.2.0"
kafka_metadata_version   = "4.2-IV0"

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
