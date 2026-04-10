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

# Kafka defaults
kafka_namespace     = "kafka"
kafka_cluster_name  = "kafka-cluster"
kafka_sasl_username = "secgov-app"

kafka_topic_partitions = {
  audit_events          = 3
  decision_audit_events = 3
}

# Keep null to use environment-based defaults in the module.
kafka_topic_replication_factor = null
kafka_topic_retention_ms       = null
