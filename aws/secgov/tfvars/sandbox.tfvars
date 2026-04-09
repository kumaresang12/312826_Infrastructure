# =============================================================================
# SecGov Sandbox Environment Configuration
# =============================================================================

environment_type = "sandbox"

# Set to false if the security-api namespace already exists in the cluster
# (e.g., created by another module or a previous deployment)
create_namespace = false

# Kafka topic defaults for sandbox/devops environments
kafka_topic_replication_factor = 1
kafka_topic_retention_ms       = 604800000 # 7 days
