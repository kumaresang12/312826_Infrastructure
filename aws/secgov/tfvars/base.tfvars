# =============================================================================
# SecGov Base Configuration
# =============================================================================
# Defaults shared across all environments. Override in per-env tfvars.
# =============================================================================

# SecGov Configuration
secgov_namespace            = "security-api"
secgov_service_account_name = "evidence-api-sa"

# Tagging
product    = "secgov"
owner      = "SRE"
managed_by = "SRE IAC DevOps"

# Feature Flags
enable_s3 = true
enable_kafka_topics = true
enable_audit = true

# Kafka defaults
kafka_namespace     = "kafka"
kafka_cluster_name  = "kafka-cluster"
kafka_sasl_username = "secgov-app"

kafka_topic_partitions = {
  audit_events          = 3
  decision_audit_events = 3
  otel_logs             = 6
  otel_metrics          = 6
  otel_traces           = 6
}

# Keep null to use environment-based defaults in the module.
# Environment-specific tfvars MUST override these when enable_kafka_topics = true.
# kafka_topic_replication_factor = null
# kafka_topic_retention_ms       = null
# kafka_topic_min_insync_replicas = null

# Audit Configuration
audit_namespace     = "audit"
audit_database_name = "audit"
audit_db_user       = "audit_user"

# Use SSM for Aurora endpoint (set to false to use explicit aurora_endpoint)
use_aurora_ssm = true

# PostgreSQL Configuration
postgresql_port     = 5432
postgresql_ssl_mode = "require"

# Database Init Job Configuration
db_init_image           = "postgres:15-alpine"
db_init_job_ttl_seconds = 300
