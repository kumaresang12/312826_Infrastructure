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
enable_kafka_user   = true
kafka_security_protocol = "SASL_PLAINTEXT"
kafka_sasl_mechanism = "SCRAM-SHA-256"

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

# Security & Governance Control Plane API resource requests/limits and replica count.
# Override in environment-specific tfvars to right-size per environment.
control_plane_api_replicas = 2
control_plane_api_resources = {
  requests_cpu    = "250m"
  requests_memory = "256Mi"
  limits_cpu      = "500m"
  limits_memory   = "512Mi"
}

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

# =============================================================================
# Shared Application Configuration
# Defaults shared by control-plane-api and otel-consumer. Every variable maps
# 1:1 to a unified SSM parameter under /${env}/riai/secgov/<var_name>.
# Override per-environment values in the environment-specific tfvars files.
# =============================================================================

# ── General ──────────────────────────────────────────────────────────────────
pythonunbuffered        = "1"
log_level               = "INFO"
opa_authz_policy        = "/v1/data/authz/v1/decision/decision"
opa_policy_version      = "v1.0.0"
# Override in staging/production tfvars with the actual browser-facing origin.
cors_origins            = "[\"http://localhost:3000\", \"http://127.0.0.1:3000\"]"
enable_security_headers = "true"

# ── Kafka ─────────────────────────────────────────────────────────────────────
kafka_serialization       = "json"
kafka_schema_registry_url = "http://localhost:8081"

# ── Kafka OTel Topics ─────────────────────────────────────────────────────────
kafka_topic_traces  = "otel-traces"
kafka_topic_logs    = "otel-logs"
kafka_topic_metrics = "otel-metrics"
otel_consumer_log_group_prefix	= "/riai/otel-consumer"

# ── Kafka Producer ────────────────────────────────────────────────────────────
kafka_producer_enable_idempotence    = "true"
kafka_producer_acks                  = "all"
kafka_producer_retries               = "3"
kafka_producer_retry_backoff_ms      = "100"
kafka_producer_linger_ms             = "5"
kafka_producer_batch_size            = "16384"
kafka_producer_compression_type      = "snappy"
kafka_producer_flush_timeout_seconds = "10.0"

# ── Kafka Decision Audit ──────────────────────────────────────────────────────
kafka_decision_audit_service         = "decision-service"
kafka_decision_audit_event_version   = "1.0"
kafka_decision_audit_event_type_base = "policy.decision.made"

# ── OpenTelemetry ─────────────────────────────────────────────────────────────
otel_enabled                         = "true"
control_plane_api_otel_service_name  = "control-plane-api"
otel_consumer_otel_service_name      = "otel-consumer"
otel_traces_exporter                 = "kafka"
otel_metrics_exporter                = "kafka"
otel_logs_exporter                   = "kafka"
otel_exporter_otlp_endpoint = "http://adot-collector-opentelemetry-collector.adot.svc.cluster.local:4317"
otel_exporter_otlp_protocol = "grpc"
otel_xray_log_correlation   = "true"

# =============================================================================
# OTel Monitoring Configuration
# =============================================================================
# Disabled by default. Enable in per-env tfvars when the ADOT Collector
# and CloudWatch monitoring for the audit consumer pipeline is needed.

enable_otel_monitoring = false

# ADOT Collector
adot_namespace            = "adot"
adot_service_account_name = "adot-collector"
adot_release_name         = "adot-collector"
adot_chart_version        = "0.108.0"
adot_image_tag            = "v0.43.1"
adot_deployment_mode      = "deployment"

adot_resources = {
  requests_cpu    = "200m"
  requests_memory = "256Mi"
  limits_cpu      = "1000m"
  limits_memory   = "512Mi"
}

# Kafka Exporter (Prometheus)
kafka_exporter_port = 9404

# Consumer Log Groups
otel_log_retention_days        = 30

# CloudWatch

# Alarm Thresholds (conservative defaults — tighten per env)
otel_consumer_lag_threshold            = 1000
otel_lag_alarm_evaluation_periods      = 5
otel_pod_restart_threshold             = 3
otel_no_consumption_evaluation_periods = 3
otel_pg_error_threshold                = 5

# Alert email — override per environment or leave empty to skip subscription
otel_alert_email = ""

# Consumer resource requests/limits base configuration
consumer_resources = {
  requests_cpu    = "100m"
  requests_memory = "256Mi"
  limits_cpu      = "250m"
  limits_memory   = "512Mi"
}
consumer_replicas     = 1
consumer_log_level    = "DEBUG"