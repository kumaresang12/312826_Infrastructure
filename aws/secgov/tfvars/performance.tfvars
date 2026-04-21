# =============================================================================
# SecGov Performance Environment Configuration
# =============================================================================

environment_type = "performance"

# Set to true for a clean environment where the namespace does not yet exist.
# Set to false if the security-api namespace already exists in the cluster
# (e.g., created by another module or a previous deployment)
create_namespace = true

# Kafka topic defaults for performance
kafka_topic_replication_factor  = 3
kafka_topic_retention_ms        = 1209600000  # 14 days
kafka_topic_min_insync_replicas = 2
