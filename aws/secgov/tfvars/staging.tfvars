# =============================================================================
# SecGov Staging Environment Configuration
# =============================================================================

environment_type = "staging"

# Set to true for a clean environment where the namespace does not yet exist.
# Set to false if the security-api namespace already exists in the cluster
# (e.g., created by another module or a previous deployment)
create_namespace = true

# Kafka topic defaults for staging
kafka_topic_replication_factor  = 2
kafka_topic_retention_ms        = 1209600000  # 14 days
kafka_topic_min_insync_replicas = 1

# OTel Monitoring — enabled in staging with production-like thresholds
enable_otel_monitoring                 = true
otel_alert_email                       = ""
otel_consumer_lag_threshold            = 1000
otel_lag_alarm_evaluation_periods      = 5
otel_pod_restart_threshold             = 3
otel_no_consumption_evaluation_periods = 3
otel_pg_error_threshold                = 5
otel_log_retention_days                = 30
