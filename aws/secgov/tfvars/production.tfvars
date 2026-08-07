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

# SSL Mode - Use require for SSL encryption without certificate verification
# (verify-full requires RDS CA certificate to be mounted in pods)
postgresql_ssl_mode = "require"

# ── OPA Management Pod Resources (Production - High Availability) ───────────
# Production uses high-availability sizing with multiple replicas and generous resources
opa_management_backend_resources = {
  requests_cpu    = "500m"
  requests_memory = "1Gi"
  limits_cpu      = "2000m"
  limits_memory   = "2Gi"
}
opa_management_backend_replicas = 3

opa_management_web_resources = {
  requests_cpu    = "200m"
  requests_memory = "512Mi"
  limits_cpu      = "1000m"
  limits_memory   = "1Gi"
}
opa_management_web_replicas = 3

# =============================================================================
# Shared Application Configuration — Production Overrides
# =============================================================================
pythonunbuffered        = "1"
log_level               = "INFO"
opa_authz_policy        = "/v1/data/authz/v1/decision/decision"
opa_policy_version      = "v1.0.0"
# TODO: update cors_origins to the production browser-facing domain before deploying.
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

# OTel Monitoring — enabled in production with strict thresholds
enable_otel_monitoring                 = false
# otel_alert_email is injected at deploy time from the OTEL_ALERT_EMAIL GitHub
# environment variable (Settings → Environments → <env> → Variables).
# When unset the base.tfvars default (empty string) is used — no SNS subscription.
otel_consumer_lag_threshold            = 1000
otel_lag_alarm_evaluation_periods      = 3
otel_pod_restart_threshold             = 3
otel_no_consumption_evaluation_periods = 2
otel_pg_error_threshold                = 5
otel_log_retention_days                = 90


# Consumer resource requests/limits for production workload
consumer_resources = {
  requests_cpu    = "250m"
  requests_memory = "512Mi"
  limits_cpu      = "500m"
  limits_memory   = "1Gi"
}
consumer_replicas     = 3
consumer_log_level    = "INFO"

# Security & Governance Control Plane API — production replica count and resource defaults
control_plane_api_replicas = 2
control_plane_api_resources = {
  requests_cpu    = "250m"
  requests_memory = "256Mi"
  limits_cpu      = "500m"
  limits_memory   = "512Mi"
}

# =============================================================================
# SecGov PostgreSQL Connection Configuration
# =============================================================================
# host/port/db/user/password sourced from /{env}/riai/audit/database_* (audit module)
secgov_postgres_pool_min = "1"
secgov_postgres_pool_max = "20"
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
  requests_cpu    = "100m"
  requests_memory = "128Mi"
  limits_cpu      = "250m"
  limits_memory   = "256Mi"
}

# =============================================================================
# Rate Limiting Configuration (Production - Strict)
# =============================================================================
# Strict rate limits for production environments to protect against
# DoS attacks, data extraction, and other security threats.

general_rate_limit_per_minute       = "60"    # 60 req/min per IP (base)
general_rate_limit_per_hour         = "1000"  # 1,000 req/hr per IP (base)
general_rate_limit_burst_per_minute = "20"    # 20 burst per minute
general_rate_limit_burst_per_hour   = "100"   # 100 burst per hour
