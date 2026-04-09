# =============================================================================
# SecGov Development Environment Configuration
# =============================================================================

environment_type = "development"

# Set to false if the security-api namespace already exists in the cluster
# (e.g., created by another module or a previous deployment)
create_namespace = false

# Kafka topic defaults for development
kafka_topic_replication_factor = 1
kafka_topic_retention_ms       = 1209600000 # 14 days
