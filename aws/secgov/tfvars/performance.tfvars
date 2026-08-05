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

# ── OPA Management Pod Resources (Performance - High Capacity) ──────────────
# Performance testing environment uses high capacity for stress testing
opa_management_backend_resources = {
  requests_cpu    = "500m"
  requests_memory = "1Gi"
  limits_cpu      = "2000m"
  limits_memory   = "2Gi"
}
opa_management_backend_replicas = 2

opa_management_web_resources = {
  requests_cpu    = "200m"
  requests_memory = "512Mi"
  limits_cpu      = "1000m"
  limits_memory   = "1Gi"
}
opa_management_web_replicas = 2

# =============================================================================
# Shared Application Configuration — Performance Overrides
# =============================================================================
pythonunbuffered        = "1"
log_level               = "INFO"
opa_authz_policy        = "/v1/data/authz/v1/decision/decision"
opa_policy_version      = "v1.0.0"
# TODO: update cors_origins to the performance browser-facing domain before deploying.
cors_origins            = "[\"http://localhost:3000\", \"http://127.0.0.1:3000\"]"
enable_security_headers = "true"

kafka_serialization       = "json"
kafka_schema_registry_url = "http://localhost:8081"

kafka_topic_traces  = "otel-traces"
kafka_topic_logs    = "otel-logs"
kafka_topic_metrics = "otel-metrics"

kafka_producer_enable_idempotence    = "true"
kafka_producer_acks                  = "all"
kafka_producer_retries               = "3"
kafka_producer_retry_backoff_ms      = "100"
kafka_producer_linger_ms             = "5"
kafka_producer_batch_size            = "16384"
kafka_producer_compression_type      = "snappy"
kafka_producer_flush_timeout_seconds = "10.0"

kafka_decision_audit_service         = "decision-service"
kafka_decision_audit_event_version   = "1.0"
kafka_decision_audit_event_type_base = "policy.decision.made"

otel_enabled                         = "false"
control_plane_api_otel_service_name  = "control-plane-api"
otel_consumer_otel_service_name      = "otel-consumer"
otel_traces_exporter                 = "none" # Original value was "kafka"
otel_metrics_exporter                = "none" # Original value was "kafka"
otel_logs_exporter                   = "none" # Original value was "kafka"
otel_exporter_otlp_endpoint = "http://adot-collector-opentelemetry-collector.adot.svc.cluster.local:4317"
otel_exporter_otlp_protocol = "grpc"
otel_xray_log_correlation   = "true"

# OTel Monitoring — disabled in performance; enable when load-testing the observability stack
enable_otel_monitoring                 = false
# otel_alert_email is injected at deploy time from the OTEL_ALERT_EMAIL GitHub
# environment variable (Settings → Environments → <env> → Variables).
# When unset the base.tfvars default (empty string) is used — no SNS subscription.
otel_consumer_lag_threshold            = 2000
otel_lag_alarm_evaluation_periods      = 5
otel_pod_restart_threshold             = 5
otel_no_consumption_evaluation_periods = 3
otel_pg_error_threshold                = 10
otel_log_retention_days                = 14

# Consumer resource requests/limits for performance testing
consumer_resources = {
  requests_cpu    = "250m"
  requests_memory = "512Mi"
  limits_cpu      = "500m"
  limits_memory   = "1024Mi"
}
consumer_replicas     = 1
consumer_log_level    = "DEBUG"

# Security & Governance Control Plane API — default replica count and resource settings for performance
control_plane_api_replicas = 2
control_plane_api_resources = {
  requests_cpu    = "250m"
  requests_memory = "512Mi"
  limits_cpu      = "500m"
  limits_memory   = "1024Mi"
}

# =============================================================================
# SecGov PostgreSQL Connection Configuration
# =============================================================================
# host/port/db/user/password sourced from /{env}/riai/audit/database_* (audit module)
secgov_postgres_pool_min = "1"
secgov_postgres_pool_max = "10"
secgov_postgres_table_waivers        = "waivers"
secgov_postgres_table_evidence_packs = "evidence_packs"

# =============================================================================
# Kafka SSL Certificate Configuration (SecGov-specific)
# =============================================================================
kafka_ssl_certificate_location = ""
kafka_ssl_key_location         = ""
# kafka_ssl_key_password — set via TF_VAR_kafka_ssl_key_password (sensitive)

# =============================================================================
# Maintenance Jobs Configuration
# =============================================================================
waiver_expiry_cron_schedule    = "0 */6 * * *"
enable_waiver_expiry_scheduler = "true"
maintenance_jobs_replicas      = 1

maintenance_jobs_resources = {
  requests_cpu    = "250m"
  requests_memory = "512Mi"
  limits_cpu      = "500m"
  limits_memory   = "1024Mi"
}

