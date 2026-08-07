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
enable_secgov_realm = true
enable_tenant_setup = true

# Kafka defaults
kafka_namespace     = "kafka"
kafka_cluster_name  = "kafka-cluster"
kafka_sasl_username = "secgov-app"

kafka_topic_partitions = {
  audit_events                = 3
  decision_audit_events       = 3
  otel_logs                   = 6
  otel_metrics                = 6
  otel_traces                 = 6
  opa_create                  = 3
  opa_update                  = 3
  opa_delete                  = 3
  opa_manage_workspace        = 3
  opa_upsert_workspace        = 3
  opa_upsert_workspace_role   = 3
  opa_upsert_workspace_action = 3
  opa_delete_workspace        = 3
  opa_delete_workspace_role   = 3
  opa_delete_workspace_action = 3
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
audit_namespace       = "audit"
audit_database_name   = "audit"
audit_database_schema = "secgov_audit"
audit_db_user         = "audit_user"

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
kafka_serialization         = "json"
kafka_schema_registry_url   = "http://localhost:8081"
kafka_security_protocol     = "PLAINTEXT"
kafka_sasl_mechanism        = "PLAIN"

# ── Kafka OTel Topics ─────────────────────────────────────────────────────────
kafka_topic_traces  = "otel-traces"
kafka_topic_logs    = "otel-logs"
kafka_topic_metrics = "otel-metrics"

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

# =============================================================================
# SecGov PostgreSQL Connection Configuration
# Shared by the control-plane-api and maintenance-jobs services.
# POSTGRES_HOST is auto-derived from local.aurora_endpoint when enable_audit = true.
# Set secgov_postgres_host to override explicitly (e.g., for non-Aurora setups).
# secgov_postgres_password and secgov_postgres_dsn must be set per-environment
# in environment-specific tfvars (or via TF_VAR_* env vars in CI/CD) — they
# are sensitive and not stored in shared tfvars.
# =============================================================================

# POSTGRES_HOST / PORT / DB / USER / PASSWORD are reused from the audit module
# SSM params (/{env}/riai/audit/database_*) — no duplicate values needed here.
# POSTGRES_DSN is not used — Aurora infrastructure does not write a DSN param;
# the individual audit params cover all required connection details.
secgov_postgres_pool_min = "1"
secgov_postgres_pool_max = "10"
secgov_postgres_table_waivers        = "waivers"
secgov_postgres_table_evidence_packs = "evidence_packs"

# =============================================================================
# Kafka SSL Certificate Configuration (SecGov-specific)
# Leave empty for PLAINTEXT/SASL_PLAINTEXT environments.
# Override per-environment when mutual TLS (mTLS) is required.
# kafka_ssl_key_password is sensitive — set via TF_VAR_kafka_ssl_key_password.
# =============================================================================

kafka_ssl_certificate_location = ""
kafka_ssl_key_location         = ""
# kafka_ssl_key_password — set via TF_VAR_kafka_ssl_key_password (sensitive)

# =============================================================================
# Maintenance Jobs Configuration
# Controls the security-maintenance-jobs deployment (waiver expiry scheduler).
# maintenance_jobs_replicas MUST remain 1 — multiple pods would cause duplicate
# waiver expiry processing against the same PostgreSQL/OPA state.
# =============================================================================

waiver_expiry_cron_schedule    = "0 */6 * * *"   # every 6 hours
enable_waiver_expiry_scheduler = "true"
maintenance_jobs_replicas      = 1

maintenance_jobs_resources = {
  requests_cpu    = "100m"
  requests_memory = "128Mi"
  limits_cpu      = "250m"
  limits_memory   = "256Mi"
}

# =============================================================================
# Control Plane API — Additional Application Configuration
# Variables used by the control-plane-api but not shared with other services.
# =============================================================================

# ── Decision API ──────────────────────────────────────────────────────────────
decision_api_url = "http://security-api.security-api.svc.cluster.local:8003"

# ── Kafka Consumer ────────────────────────────────────────────────────────────
kafka_consumer_topic                 = "secgov.audit.events"
kafka_consumer_group_id              = "audit-events-consumer-group"
kafka_consumer_auto_offset_reset     = "earliest"
kafka_consumer_enable_auto_commit    = "false"
kafka_consumer_max_poll_interval_ms  = "300000"
kafka_consumer_session_timeout_ms    = "45000"
kafka_consumer_heartbeat_interval_ms = "3000"
kafka_consumer_poll_timeout_seconds  = "1.0"

# =============================================================================
# OPA Management Consumer Configuration
# =============================================================================
# Variables for the OPA Management Kafka consumer SSM parameters.
# Consumed by opa-management_build-deploy-opa-management.yml to populate
# k8s manifests for the consumer deployment via envsubst.
#
# Sensitive credentials (opa_mgmt_github_pat, opa_mgmt_github_app_id,
# opa_mgmt_github_app_installation_id, opa_mgmt_github_app_private_key)
# must be passed via TF_VAR_* in CI/CD — they are not stored here.
# =============================================================================

# Feature flag — set true in environments where OPA Management is deployed
enable_opa_management = true

# ── OPA Management Backend Pod Resources & Replicas ────────────────────────────
opa_management_backend_resources = {
  requests_cpu    = "100m"
  requests_memory = "256Mi"
  limits_cpu      = "500m"
  limits_memory   = "512Mi"
}
opa_management_backend_replicas = 1

# ── OPA Management Web (Frontend) Pod Resources & Replicas ─────────────────────
opa_management_web_resources = {
  requests_cpu    = "50m"
  requests_memory = "128Mi"
  limits_cpu      = "250m"
  limits_memory   = "256Mi"
}
opa_management_web_replicas = 1

# ── Observability & pod sizing ────────────────────────────────────────────────
opa_management_log_level                 = "INFO"
opa_management_consumer_replicas         = 1
opa_management_consumer_requests_cpu     = "100m"
opa_management_consumer_limits_cpu       = "500m"
opa_management_consumer_requests_memory  = "256Mi"
opa_management_consumer_limits_memory    = "512Mi"

# ── Kafka consumer settings ───────────────────────────────────────────────────
opa_management_kafka_consumer_topics               = "opa_create,opa_update,opa_delete,opa_manage_workspace"
opa_management_kafka_consumer_group_id             = "opa-management-consumer-group"
opa_management_kafka_consumer_auto_offset_reset    = "earliest"
opa_management_kafka_consumer_enable_auto_commit   = "false"
opa_management_kafka_consumer_max_poll_interval_ms = "300000"
opa_management_kafka_consumer_session_timeout_ms   = "45000"
opa_management_kafka_consumer_heartbeat_interval_ms = "3000"
opa_management_kafka_consumer_poll_timeout_seconds = "1.0"
opa_management_kafka_audit_topic                   = "secgov.audit.events"

# ── GitHub integration (shared with 312826_OPA-Management backend, and 312826_sre-sec-and-gov-control-plane-consumer opa-management) ────────────
opa_mgmt_github_auth_method                    = "github_app"
opa_mgmt_github_api_url                        = "https://api.github.com"
opa_mgmt_github_owner                          = "Accenture-NEU"
opa_mgmt_github_repo                           = "312826_OPA_Policies"
opa_mgmt_github_app_jwt_lifetime_seconds       = "540"
opa_mgmt_github_app_token_refresh_skew_minutes = "5"
opa_mgmt_github_app_private_key_path           = ""
# Sensitive / credential values — set via TF_VAR_* in CI/CD (GitHub Settings → Environments).
# SSM parameters for these are skipped entirely when the variable is empty,
# preventing AWS validation errors and avoiding stale placeholder values.
# opa_mgmt_github_pat                   → secrets.OPA_MGMT_GITHUB_PAT           (only needed for PAT auth)
# opa_mgmt_github_app_id                → vars.OPA_MGMT_GITHUB_APP_ID
# opa_mgmt_github_app_installation_id   → vars.OPA_MGMT_GITHUB_APP_INSTALLATION_ID
# opa_mgmt_github_app_private_key       → secrets.OPA_MGMT_GITHUB_APP_PRIVATE_KEY
# opa_mgmt_session_secret               → secrets.OPA_MGMT_SESSION_SECRET
# opa_mgmt_postgres_dsn                 → secrets.OPA_MGMT_POSTGRES_DSN         (optional)

# =============================================================================
# Rate Limiting Configuration (Nginx)
# =============================================================================
# GENERAL_ prefixed rate limiting parameters applied by default to all services.
# Controls nginx rate limiting via environment variables in Security API and
# Control Plane API containers. Rate-limited requests receive 429 response.
# Override in per-environment tfvars to adjust limits for each environment.

general_rate_limit_per_minute       = "60"    # max requests per minute per IP
general_rate_limit_per_hour         = "1000"  # max requests per hour per IP
general_rate_limit_burst_per_minute = "20"    # burst allowance per minute
general_rate_limit_burst_per_hour   = "100"   # burst allowance per hour