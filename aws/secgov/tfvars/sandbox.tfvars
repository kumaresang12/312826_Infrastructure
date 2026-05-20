# =============================================================================
# SecGov Sandbox Environment Configuration
# =============================================================================

environment_type = "sandbox"

# Set to true for a clean environment where the namespace does not yet exist.
# Set to false if the security-api namespace already exists in the cluster
# (e.g., created by another module or a previous deployment)
create_namespace = true

# Enable automatic tenant_a Keycloak setup (realm + clients + users + roles).
# The Keycloak pipeline must be applied first so that
# /{env}/riai/keycloak/external_url exists in SSM.
# Requires secrets: KEYCLOAK_ADMIN_PASSWORD, TENANT_USERS_PASSWORD
enable_tenant_setup = true

# Kafka Configuration - PLAINTEXT (no authentication)
enable_kafka_user = false
kafka_security_protocol = "PLAINTEXT"
kafka_sasl_mechanism = "NONE"

# Kafka topic defaults for sandbox/devops environments
kafka_topic_replication_factor  = 1
kafka_topic_retention_ms        = 604800000   # 7 days
kafka_topic_min_insync_replicas = 1

# Audit - Keep jobs longer for debugging
db_init_job_ttl_seconds = 600

# =============================================================================
# Shared Application Configuration — Sandbox Overrides
# =============================================================================
pythonunbuffered        = "1"
log_level               = "DEBUG"
opa_authz_policy        = "/v1/data/authz/v1/decision/decision"
opa_policy_version      = "v1.0.0"
cors_origins            = "[\"http://localhost:3000\", \"http://127.0.0.1:3000\"]"
enable_security_headers = "true"

kafka_serialization       = "json"
kafka_schema_registry_url = "http://localhost:8081"

kafka_topic_traces  = "otel-traces"
kafka_topic_logs    = "otel-logs"
kafka_topic_metrics = "otel-metrics"
otel_consumer_log_group_prefix	= "/riai/otel-consumer"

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

otel_enabled                         = "true"
control_plane_api_otel_service_name  = "control-plane-api"
otel_consumer_otel_service_name      = "otel-consumer"
otel_traces_exporter                 = "kafka" # Original value was "kafka"
otel_metrics_exporter                = "kafka" # Original value was "kafka"
otel_logs_exporter                   = "kafka" # Original value was "kafka"
otel_exporter_otlp_endpoint = "http://adot-collector-opentelemetry-collector.adot.svc.cluster.local:4317"
otel_exporter_otlp_protocol = "grpc"
otel_xray_log_correlation   = "true"

# OTel Monitoring — enabled in sandbox for early validation
enable_otel_monitoring                 = true
# All sandbox environments share the same otel_consumer_log_group_prefix
# (/riai/otel-consumer), so the CloudWatch log group already exists once any
# sandbox environment has applied the otel_monitoring module. Set
# import_adot_log_group = true so OpenTofu imports the existing group into
# state instead of failing with ResourceAlreadyExistsException.
import_adot_log_group                  = true
# otel_alert_email is injected at deploy time from the OTEL_ALERT_EMAIL GitHub
# environment variable (Settings → Environments → <env> → Variables).
# When unset the base.tfvars default (empty string) is used — no SNS subscription.
otel_consumer_lag_threshold            = 5000  # more lenient for sandbox load
otel_lag_alarm_evaluation_periods      = 5
otel_pod_restart_threshold             = 5
otel_no_consumption_evaluation_periods = 3
otel_pg_error_threshold                = 10
otel_log_retention_days                = 7

# Consumer resource requests/limits for sandbox
consumer_resources = {
  requests_cpu    = "100m"
  requests_memory = "256Mi"
  limits_cpu      = "250m"
  limits_memory   = "512Mi"
}
consumer_replicas     = 1
consumer_log_level    = "DEBUG"

# Security & Governance Control Plane API — sandbox replica count and resource settings
control_plane_api_replicas = 2
control_plane_api_resources = {
  requests_cpu    = "250m"
  requests_memory = "256Mi"
  limits_cpu      = "500m"
  limits_memory   = "512Mi"
}
