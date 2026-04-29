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

# =============================================================================
# Control Plane API — Application Configuration
# =============================================================================
# Defaults shared across all environments. Every variable maps 1:1 to an SSM
# parameter under /${env}/riai/secgov/control_plane_api/. Override per-env
# values in the environment-specific tfvars files.
# =============================================================================

# ── General ──────────────────────────────────────────────────────────────────
control_plane_api_pythonunbuffered        = "1"
control_plane_api_log_level               = "INFO"
control_plane_api_opa_authz_policy        = "/v1/data/authz/v1/decision/decision"
control_plane_api_opa_policy_version      = "v1.0.0"
# Override in staging/production tfvars with the actual browser-facing origin.
control_plane_api_cors_origins            = "[\"http://localhost:3000\", \"http://127.0.0.1:3000\"]"
control_plane_api_enable_security_headers = "true"

# ── Kafka ─────────────────────────────────────────────────────────────────────
control_plane_api_kafka_serialization       = "json"
control_plane_api_kafka_schema_registry_url = "http://localhost:8081"

# ── Kafka Producer ────────────────────────────────────────────────────────────
control_plane_api_kafka_producer_enable_idempotence    = "true"
control_plane_api_kafka_producer_acks                  = "all"
control_plane_api_kafka_producer_retries               = "3"
control_plane_api_kafka_producer_retry_backoff_ms      = "100"
control_plane_api_kafka_producer_linger_ms             = "5"
control_plane_api_kafka_producer_batch_size            = "16384"
control_plane_api_kafka_producer_compression_type      = "snappy"
control_plane_api_kafka_producer_flush_timeout_seconds = "10.0"

# ── Kafka Topics ──────────────────────────────────────────────────────────────
control_plane_api_kafka_topic_traces  = "otel-traces"
control_plane_api_kafka_topic_logs    = "otel-logs"
control_plane_api_kafka_topic_metrics = "otel-metrics"

# ── Kafka Decision Audit ──────────────────────────────────────────────────────
control_plane_api_kafka_decision_audit_service         = "decision-service"
control_plane_api_kafka_decision_audit_event_version   = "1.0"
control_plane_api_kafka_decision_audit_event_type_base = "policy.decision.made"

# ── OpenTelemetry ─────────────────────────────────────────────────────────────
control_plane_api_otel_enabled                = "true"
control_plane_api_otel_service_name           = "control-plane-api"
control_plane_api_otel_traces_exporter        = "kafka"
control_plane_api_otel_metrics_exporter       = "kafka"
control_plane_api_otel_logs_exporter          = "kafka"
control_plane_api_otel_exporter_otlp_endpoint = "http://adot-collector-opentelemetry-collector.adot.svc.cluster.local:4317"
control_plane_api_otel_exporter_otlp_protocol = "grpc"
control_plane_api_otel_xray_log_correlation   = "true"

# ── OTel Consumer OpenTelemetry ───────────────────────────────────────────────
otel_consumer_otel_enabled                  = "true"
otel_consumer_otel_service_name             = "otel-consumer"
otel_consumer_otel_traces_exporter          = "otlp"
otel_consumer_otel_metrics_exporter         = "otlp"
otel_consumer_otel_logs_exporter            = "otlp"
otel_consumer_otel_exporter_otlp_protocol   = "grpc"
otel_consumer_otel_xray_log_correlation     = "true"

# ── General ──────────────────────────────────────────────────────────────────
otel_consumer_pythonunbuffered        = "1"
otel_consumer_log_level               = "INFO"
otel_consumer_opa_authz_policy        = "/v1/data/authz/v1/decision/decision"
otel_consumer_opa_policy_version      = "v1.0.0"
# Override in staging/production tfvars with the actual browser-facing origin.
otel_consumer_cors_origins            = "[\"http://localhost:3000\", \"http://127.0.0.1:3000\"]"
otel_consumer_enable_security_headers = "true"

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
