# =============================================================================
# SecGov production Environment Configuration
# =============================================================================

environment_type = "production"

# Set to true for a clean environment where the namespace does not yet exist.
# Set to false if the security-api namespace already exists in the cluster
# (e.g., created by another module or a previous deployment)
create_namespace = true

# Kafka topic defaults for production
kafka_topic_replication_factor  = 3
kafka_topic_retention_ms        = 2592000000  # 30 days
kafka_topic_min_insync_replicas = 2

# Audit - Clean up quickly in production
db_init_job_ttl_seconds = 120

# SSL Mode - Use verify-full in production for enhanced security
postgresql_ssl_mode = "verify-full"
