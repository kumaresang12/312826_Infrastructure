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

# =============================================================================
# Control Plane API — Production Overrides
# =============================================================================
control_plane_api_pythonunbuffered        = "1"
control_plane_api_log_level               = "INFO"
control_plane_api_opa_authz_policy        = "/v1/data/authz/v1/decision/decision"
control_plane_api_opa_policy_version      = "v1.0.0"
# TODO: update cors_origins to the production browser-facing domain before deploying.
control_plane_api_cors_origins            = "[\"http://localhost:3000\", \"http://127.0.0.1:3000\"]"
control_plane_api_enable_security_headers = "true"

control_plane_api_kafka_serialization       = "json"
control_plane_api_kafka_schema_registry_url = "http://localhost:8081"

control_plane_api_kafka_producer_enable_idempotence    = "true"
control_plane_api_kafka_producer_acks                  = "all"
control_plane_api_kafka_producer_retries               = "3"
control_plane_api_kafka_producer_retry_backoff_ms      = "100"
control_plane_api_kafka_producer_linger_ms             = "5"
control_plane_api_kafka_producer_batch_size            = "16384"
control_plane_api_kafka_producer_compression_type      = "snappy"
control_plane_api_kafka_producer_flush_timeout_seconds = "10.0"

control_plane_api_kafka_topic_traces  = "otel-traces"
control_plane_api_kafka_topic_logs    = "otel-logs"
control_plane_api_kafka_topic_metrics = "otel-metrics"

control_plane_api_kafka_decision_audit_service         = "decision-service"
control_plane_api_kafka_decision_audit_event_version   = "1.0"
control_plane_api_kafka_decision_audit_event_type_base = "policy.decision.made"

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

# OTel Monitoring — enabled in production with strict thresholds
enable_otel_monitoring                 = true
otel_alert_email                       = ""
otel_consumer_lag_threshold            = 1000
otel_lag_alarm_evaluation_periods      = 3
otel_pod_restart_threshold             = 3
otel_no_consumption_evaluation_periods = 2
otel_pg_error_threshold                = 5
otel_log_retention_days                = 90
