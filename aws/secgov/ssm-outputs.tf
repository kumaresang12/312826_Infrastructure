# =============================================================================
# SSM Parameter Store - Write Outputs for Downstream Pipelines
# =============================================================================

# -----------------------------------------------------------------------------
# S3 + IRSA Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "s3_bucket_name" {
  count = var.enable_s3 ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/s3_bucket_name"
  type        = "String"
  value       = module.s3[0].bucket_name
  description = "S3 bucket name for Evidence API file storage"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "s3_bucket_arn" {
  count = var.enable_s3 ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/s3_bucket_arn"
  type        = "String"
  value       = module.s3[0].bucket_arn
  description = "S3 bucket ARN for Evidence API file storage"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "iam_role_arn" {
  count = var.enable_s3 ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/iam_role_arn"
  type        = "String"
  value       = module.s3[0].irsa_role_arn
  description = "IRSA role ARN for Evidence API pod S3 access"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "service_account_name" {
  count = var.enable_s3 ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/service_account_name"
  type        = "String"
  value       = module.s3[0].service_account_name
  description = "Kubernetes ServiceAccount name for Evidence API"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "namespace" {
  count = var.enable_s3 ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/namespace"
  type        = "String"
  value       = module.s3[0].namespace
  description = "Kubernetes namespace for the Evidence API"
  overwrite   = true

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Keycloak Tenant Realm Configuration Outputs
# Published when enable_tenant_setup = true so that the Evidence API
# Kubernetes deployment can consume the active tenant realm settings.
# OIDC issuer URL is derived from the Keycloak external URL + realm name.
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "keycloak_realm_name" {
  count = var.enable_tenant_setup ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/keycloak_realm_name"
  type        = "String"
  value       = module.keycloak_tenant[0].realm_name
  description = "Active Keycloak realm name for Evidence API JWT validation (tenant_a)"
  overwrite   = true

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Kafka Topic Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "secgov_kafka_audit_topic_name" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/kafka_topic_name"
  type        = "String"
  value       = local.kafka_topic_definitions["secgov-audit-events"].topic_name
  description = "Primary SecGov Kafka topic name"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_url" {
  count = var.enable_tenant_setup ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/keycloak_url"
  type        = "String"
  value       = local.keycloak_external_url
  description = "Keycloak external URL for Evidence API authentication"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "secgov_kafka_decision_audit_topic_name" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/decision_kafka_topic_name"
  type        = "String"
  value       = local.kafka_topic_definitions["secgov-decision-audit-events"].topic_name
  description = "Decision audit Kafka topic name"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_issuer_url" {
  count = var.enable_tenant_setup ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/keycloak_issuer_url"
  type        = "String"
  value       = "${local.keycloak_external_url}/realms/${module.keycloak_tenant[0].realm_name}"
  description = "Keycloak OIDC issuer URL for Evidence API token validation"
  overwrite   = true

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Kafka Connection & Authentication Outputs (SecGov-specific)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "secgov_kafka_sasl_username" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/kafka/sasl_username"
  type        = "String"
  value       = var.kafka_sasl_username
  description = "Kafka SASL username for SecGov producers/consumers"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "secgov_kafka_sasl_password" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/kafka/sasl_password"
  type        = "SecureString"
  value       = var.enable_kafka_user ? random_password.secgov_kafka_sasl_password[0].result : "plaintext-no-password-needed"
  description = "Kafka SASL password for SecGov producers/consumers (SCRAM-SHA-512)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "secgov_kafka_security_protocol" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/kafka/security_protocol"
  type        = "String"
  value       = var.kafka_security_protocol
  description = "Kafka security protocol for SecGov producers/consumers"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "secgov_kafka_sasl_mechanism" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/kafka/sasl_mechanism"
  type        = "String"
  value       = var.kafka_sasl_mechanism
  description = "SASL mechanism for SecGov Kafka authentication"
  overwrite   = true

  tags = local.common_tags
}

# -------------------------------------------------------------------------
# Audit Database Schema
# -------------------------------------------------------------------------
resource "aws_ssm_parameter" "secgov_kafka_audit_database_schema" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/sec_gov_ctrl_plane_audit_database_schema"
  type        = "String"
  value       = var.audit_database_schema
  description = "PostgreSQL schema name for SecGov audit database"
  overwrite   = true

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Audit Database Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "audit_namespace" {
  count = var.enable_audit ? 1 : 0

  name        = "${local.ssm_prefix}/audit/namespace"
  type        = "SecureString"
  value       = module.audit_aurora[0].namespace
  description = "Kubernetes namespace where Audit is deployed"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "audit_database_name" {
  count = var.enable_audit ? 1 : 0

  name        = "${local.ssm_prefix}/audit/database_name"
  type        = "SecureString"
  value       = module.audit_aurora[0].audit_database_name
  description = "Audit database name"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "audit_database_host" {
  count = var.enable_audit ? 1 : 0

  name        = "${local.ssm_prefix}/audit/database_host"
  type        = "SecureString"
  value       = module.audit_aurora[0].audit_database_host
  description = "Audit database host (Aurora endpoint)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "audit_database_port" {
  count = var.enable_audit ? 1 : 0

  name        = "${local.ssm_prefix}/audit/database_port"
  type        = "SecureString"
  value       = module.audit_aurora[0].audit_database_port
  description = "Audit database port"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "audit_database_user" {
  count = var.enable_audit ? 1 : 0

  name        = "${local.ssm_prefix}/audit/database_user"
  type        = "SecureString"
  value       = module.audit_aurora[0].audit_database_user
  description = "Audit database username"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "audit_database_password" {
  count = var.enable_audit ? 1 : 0

  name        = "${local.ssm_prefix}/audit/database_password"
  type        = "SecureString"
  value       = module.audit_aurora[0].audit_database_password
  description = "Audit database password"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "audit_database_schema" {
  count = var.enable_audit ? 1 : 0

  name        = "${local.ssm_prefix}/audit/database_schema"
  type        = "String"
  value       = var.audit_database_schema
  description = "PostgreSQL schema where audit tables (including waivers) reside (POSTGRES_SCHEMA)"
  overwrite   = true

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# OTel Monitoring Outputs
# Published when enable_otel_monitoring = true so other modules or apps can
# consume the OTLP endpoint, SNS ARN, and metric namespace.
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "otel_otlp_endpoint" {
  count = var.enable_otel_monitoring ? 1 : 0

  name        = "${local.ssm_prefix}/otel/otlp_endpoint"
  type        = "String"
  value       = module.otel_monitoring[0].adot_otlp_endpoint
  description = "OTLP gRPC endpoint of the ADOT Collector for audit consumer applications"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_adot_namespace" {
  count = var.enable_otel_monitoring ? 1 : 0

  name        = "${local.ssm_prefix}/otel/adot_namespace"
  type        = "String"
  value       = module.otel_monitoring[0].adot_namespace
  description = "Kubernetes namespace where the ADOT Collector is deployed"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_sns_topic_arn" {
  count = var.enable_otel_monitoring ? 1 : 0

  name        = "${local.ssm_prefix}/otel/sns_topic_arn"
  type        = "String"
  value       = module.otel_monitoring[0].sns_topic_arn
  description = "SNS topic ARN for OTel monitoring alarm notifications"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_cloudwatch_metric_namespace" {
  count = var.enable_otel_monitoring ? 1 : 0

  name        = "${local.ssm_prefix}/otel/cloudwatch_metric_namespace"
  type        = "String"
  value       = module.otel_monitoring[0].cloudwatch_metric_namespace
  description = "CloudWatch custom metric namespace for audit consumer pipeline"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_irsa_role_arn" {
  count = var.enable_otel_monitoring ? 1 : 0

  name        = "${local.ssm_prefix}/otel/irsa_role_arn"
  type        = "String"
  value       = module.otel_monitoring[0].adot_irsa_role_arn
  description = "IAM Role ARN for the ADOT Collector IRSA"
  overwrite   = true

  tags = local.common_tags
}

# =============================================================================
# Shared Application Variables — control-plane-api and otel-consumer
# Single SSM parameter per env var at /riai/secgov/<var_name>.
# Both services read from these unified paths. Override per-environment
# via the unified variables in the corresponding tfvars file.
# =============================================================================

# ── General ──────────────────────────────────────────────────────────────────

resource "aws_ssm_parameter" "pythonunbuffered" {
  name        = "${local.ssm_prefix}/secgov/pythonunbuffered"
  type        = "String"
  value       = var.pythonunbuffered
  description = "Disable Python output buffering (PYTHONUNBUFFERED)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "log_level" {
  name        = "${local.ssm_prefix}/secgov/log_level"
  type        = "String"
  value       = var.log_level
  description = "Application log level for all SecGov services (LOG_LEVEL)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_authz_policy" {
  name        = "${local.ssm_prefix}/secgov/opa_authz_policy"
  type        = "String"
  value       = var.opa_authz_policy
  description = "OPA policy path used for authorisation decisions (OPA_AUTHZ_POLICY)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_policy_version" {
  name        = "${local.ssm_prefix}/secgov/opa_policy_version"
  type        = "String"
  value       = var.opa_policy_version
  description = "OPA policy schema version (OPA_POLICY_VERSION)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "cors_origins" {
  name        = "${local.ssm_prefix}/secgov/cors_origins"
  type        = "String"
  value       = var.cors_origins
  description = "JSON array of allowed CORS origins (CORS_ORIGINS)"
  overwrite   = true

  tags = local.common_tags
}

# ─ Consumer Resources ───────────────────────────────────────────────────

resource "aws_ssm_parameter" "consumer_resources_requests_cpu" {
  name        = "${local.ssm_prefix}/secgov/consumer/requests_cpu"
  type        = "String"
  value       = var.consumer_resources.requests_cpu
  description = "CPU request for consumer pods (CONSUMER_REQUESTS_CPU)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "consumer_resources_requests_memory" {
  name        = "${local.ssm_prefix}/secgov/consumer/requests_memory"
  type        = "String"
  value       = var.consumer_resources.requests_memory
  description = "Memory request for consumer pods (CONSUMER_REQUESTS_MEMORY)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "consumer_resources_limits_cpu" {
  name        = "${local.ssm_prefix}/secgov/consumer/limits_cpu"
  type        = "String"
  value       = var.consumer_resources.limits_cpu
  description = "CPU limit for consumer pods (CONSUMER_LIMITS_CPU)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "consumer_resources_limits_memory" {
  name        = "${local.ssm_prefix}/secgov/consumer/limits_memory"
  type        = "String"
  value       = var.consumer_resources.limits_memory
  description = "Memory limit for consumer pods (CONSUMER_LIMITS_MEMORY)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "consumer_replicas" {
  name        = "${local.ssm_prefix}/secgov/consumer/replicas"
  type        = "String"
  value       = tostring(var.consumer_replicas)
  description = "Number of consumer pod replicas (CONSUMER_REPLICAS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "consumer_log_level" {
  name        = "${local.ssm_prefix}/secgov/consumer/log_level"
  type        = "String"
  value       = var.consumer_log_level
  description = "Log level for consumer applications (CONSUMER_LOG_LEVEL)"
  overwrite   = true

  tags = local.common_tags
}

# ─ Control Plane API Resources & Replicas ────────────────────────────────────

resource "aws_ssm_parameter" "control_plane_api_replicas" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/replicas"
  type        = "String"
  value       = tostring(var.control_plane_api_replicas)
  description = "Number of control plane API pod replicas (SECURITY_API_REPLICAS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_resources_requests_cpu" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/requests_cpu"
  type        = "String"
  value       = var.control_plane_api_resources.requests_cpu
  description = "CPU request for the control plane API pod (SECURITY_API_REQUESTS_CPU)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_resources_requests_memory" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/requests_memory"
  type        = "String"
  value       = var.control_plane_api_resources.requests_memory
  description = "Memory request for the control plane API pod (SECURITY_API_REQUESTS_MEMORY)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_resources_limits_cpu" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/limits_cpu"
  type        = "String"
  value       = var.control_plane_api_resources.limits_cpu
  description = "CPU limit for the control plane API pod (SECURITY_API_LIMITS_CPU)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_resources_limits_memory" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/limits_memory"
  type        = "String"
  value       = var.control_plane_api_resources.limits_memory
  description = "Memory limit for the control plane API pod (SECURITY_API_LIMITS_MEMORY)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "enable_security_headers" {
  name        = "${local.ssm_prefix}/secgov/enable_security_headers"
  type        = "String"
  value       = var.enable_security_headers
  description = "Toggle security response headers (ENABLE_SECURITY_HEADERS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "decision_api_url" {
  name        = "${local.ssm_prefix}/secgov/decision_api_url"
  type        = "String"
  value       = var.decision_api_url
  description = "Internal URL for the decision API service (DECISION_API_URL)"
  overwrite   = true

  tags = local.common_tags
}

# ── Kafka ─────────────────────────────────────────────────────────────────────

resource "aws_ssm_parameter" "kafka_serialization" {
  name        = "${local.ssm_prefix}/secgov/kafka_serialization"
  type        = "String"
  value       = var.kafka_serialization
  description = "Kafka message serialization format (KAFKA_SERIALIZATION)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_schema_registry_url" {
  name        = "${local.ssm_prefix}/secgov/kafka_schema_registry_url"
  type        = "String"
  value       = var.kafka_schema_registry_url
  description = "Schema Registry URL (KAFKA_SCHEMA_REGISTRY_URL)"
  overwrite   = true

  tags = local.common_tags
}

# ── Kafka OTel Topics ─────────────────────────────────────────────────────────

resource "aws_ssm_parameter" "kafka_topic_traces" {
  name        = "${local.ssm_prefix}/secgov/kafka_topic_traces"
  type        = "String"
  value       = var.kafka_topic_traces
  description = "Kafka topic for OTel trace events (KAFKA_TOPIC_TRACES)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_topic_logs" {
  name        = "${local.ssm_prefix}/secgov/kafka_topic_logs"
  type        = "String"
  value       = var.kafka_topic_logs
  description = "Kafka topic for OTel log events (KAFKA_TOPIC_LOGS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_topic_metrics" {
  name        = "${local.ssm_prefix}/secgov/kafka_topic_metrics"
  type        = "String"
  value       = var.kafka_topic_metrics
  description = "Kafka topic for OTel metric events (KAFKA_TOPIC_METRICS)"
  overwrite   = true

  tags = local.common_tags
}

# ── Kafka Producer ────────────────────────────────────────────────────────────

resource "aws_ssm_parameter" "kafka_producer_enable_idempotence" {
  name        = "${local.ssm_prefix}/secgov/kafka_producer_enable_idempotence"
  type        = "String"
  value       = var.kafka_producer_enable_idempotence
  description = "Enable idempotent Kafka producer (KAFKA_PRODUCER_ENABLE_IDEMPOTENCE)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_producer_acks" {
  name        = "${local.ssm_prefix}/secgov/kafka_producer_acks"
  type        = "String"
  value       = var.kafka_producer_acks
  description = "Producer acknowledgement mode (KAFKA_PRODUCER_ACKS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_producer_retries" {
  name        = "${local.ssm_prefix}/secgov/kafka_producer_retries"
  type        = "String"
  value       = var.kafka_producer_retries
  description = "Producer retries on transient failures (KAFKA_PRODUCER_RETRIES)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_producer_retry_backoff_ms" {
  name        = "${local.ssm_prefix}/secgov/kafka_producer_retry_backoff_ms"
  type        = "String"
  value       = var.kafka_producer_retry_backoff_ms
  description = "Backoff in ms between producer retries (KAFKA_PRODUCER_RETRY_BACKOFF_MS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_producer_linger_ms" {
  name        = "${local.ssm_prefix}/secgov/kafka_producer_linger_ms"
  type        = "String"
  value       = var.kafka_producer_linger_ms
  description = "Linger time in ms before the producer sends a batch (KAFKA_PRODUCER_LINGER_MS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_producer_batch_size" {
  name        = "${local.ssm_prefix}/secgov/kafka_producer_batch_size"
  type        = "String"
  value       = var.kafka_producer_batch_size
  description = "Maximum bytes per producer batch (KAFKA_PRODUCER_BATCH_SIZE)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_producer_compression_type" {
  name        = "${local.ssm_prefix}/secgov/kafka_producer_compression_type"
  type        = "String"
  value       = var.kafka_producer_compression_type
  description = "Compression algorithm used by the Kafka producer (KAFKA_PRODUCER_COMPRESSION_TYPE)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_producer_flush_timeout_seconds" {
  name        = "${local.ssm_prefix}/secgov/kafka_producer_flush_timeout_seconds"
  type        = "String"
  value       = var.kafka_producer_flush_timeout_seconds
  description = "Seconds to wait when flushing the producer buffer on shutdown (KAFKA_PRODUCER_FLUSH_TIMEOUT_SECONDS)"
  overwrite   = true

  tags = local.common_tags
}

# ── Kafka Consumer ────────────────────────────────────────────────────────────

resource "aws_ssm_parameter" "kafka_consumer_topic" {
  name        = "${local.ssm_prefix}/secgov/kafka_consumer_topic"
  type        = "String"
  value       = var.kafka_consumer_topic
  description = "Kafka topic the control-plane-api consumer subscribes to (KAFKA_CONSUMER_TOPIC)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_consumer_group_id" {
  name        = "${local.ssm_prefix}/secgov/kafka_consumer_group_id"
  type        = "String"
  value       = var.kafka_consumer_group_id
  description = "Kafka consumer group ID for the control-plane-api (KAFKA_CONSUMER_GROUP_ID)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_consumer_auto_offset_reset" {
  name        = "${local.ssm_prefix}/secgov/kafka_consumer_auto_offset_reset"
  type        = "String"
  value       = var.kafka_consumer_auto_offset_reset
  description = "Auto offset reset strategy for the Kafka consumer (KAFKA_CONSUMER_AUTO_OFFSET_RESET)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_consumer_enable_auto_commit" {
  name        = "${local.ssm_prefix}/secgov/kafka_consumer_enable_auto_commit"
  type        = "String"
  value       = var.kafka_consumer_enable_auto_commit
  description = "Enable automatic offset commit for the Kafka consumer (KAFKA_CONSUMER_ENABLE_AUTO_COMMIT)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_consumer_max_poll_interval_ms" {
  name        = "${local.ssm_prefix}/secgov/kafka_consumer_max_poll_interval_ms"
  type        = "String"
  value       = var.kafka_consumer_max_poll_interval_ms
  description = "Maximum delay in ms between consumer poll calls (KAFKA_CONSUMER_MAX_POLL_INTERVAL_MS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_consumer_session_timeout_ms" {
  name        = "${local.ssm_prefix}/secgov/kafka_consumer_session_timeout_ms"
  type        = "String"
  value       = var.kafka_consumer_session_timeout_ms
  description = "Kafka consumer session timeout in ms (KAFKA_CONSUMER_SESSION_TIMEOUT_MS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_consumer_heartbeat_interval_ms" {
  name        = "${local.ssm_prefix}/secgov/kafka_consumer_heartbeat_interval_ms"
  type        = "String"
  value       = var.kafka_consumer_heartbeat_interval_ms
  description = "Interval in ms between consumer heartbeats (KAFKA_CONSUMER_HEARTBEAT_INTERVAL_MS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_consumer_poll_timeout_seconds" {
  name        = "${local.ssm_prefix}/secgov/kafka_consumer_poll_timeout_seconds"
  type        = "String"
  value       = var.kafka_consumer_poll_timeout_seconds
  description = "Timeout in seconds for each consumer poll call (KAFKA_CONSUMER_POLL_TIMEOUT_SECONDS)"
  overwrite   = true

  tags = local.common_tags
}

# ── Kafka Audit Topics ────────────────────────────────────────────────────────

resource "aws_ssm_parameter" "kafka_audit_topic" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/kafka_audit_topic"
  type        = "String"
  value       = local.kafka_topic_definitions["secgov-audit-events"].topic_name
  description = "Kafka topic name for SecGov audit events (KAFKA_AUDIT_TOPIC)"
  overwrite   = true

  tags = local.common_tags
}

# ── Kafka Decision Audit ──────────────────────────────────────────────────────

resource "aws_ssm_parameter" "kafka_decision_audit_service" {
  name        = "${local.ssm_prefix}/secgov/kafka_decision_audit_service"
  type        = "String"
  value       = var.kafka_decision_audit_service
  description = "Logical service name stamped on decision audit events (KAFKA_DECISION_AUDIT_SERVICE)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_decision_audit_event_version" {
  name        = "${local.ssm_prefix}/secgov/kafka_decision_audit_event_version"
  type        = "String"
  value       = var.kafka_decision_audit_event_version
  description = "Schema version for decision audit events (KAFKA_DECISION_AUDIT_EVENT_VERSION)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "kafka_decision_audit_event_type_base" {
  name        = "${local.ssm_prefix}/secgov/kafka_decision_audit_event_type_base"
  type        = "String"
  value       = var.kafka_decision_audit_event_type_base
  description = "Base event type string for decision audit events (KAFKA_DECISION_AUDIT_EVENT_TYPE_BASE)"
  overwrite   = true

  tags = local.common_tags
}

# ── OpenTelemetry ─────────────────────────────────────────────────────────────

resource "aws_ssm_parameter" "otel_enabled" {
  name        = "${local.ssm_prefix}/secgov/otel_enabled"
  type        = "String"
  value       = var.otel_enabled
  description = "Master switch for the OTel SDK (OTEL_ENABLED)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_otel_service_name" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/otel_service_name"
  type        = "String"
  value       = var.control_plane_api_otel_service_name
  description = "OTel service name for the control-plane-api (OTEL_SERVICE_NAME)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_consumer_otel_service_name" {
  name        = "${local.ssm_prefix}/secgov/otel_consumer/otel_service_name"
  type        = "String"
  value       = var.otel_consumer_otel_service_name
  description = "OTel service name for the otel-consumer (OTEL_SERVICE_NAME)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_environment" {
  name        = "${local.ssm_prefix}/secgov/otel_environment"
  type        = "String"
  value       = var.environment_name
  description = "Deployment environment tag sent with all OTel telemetry (OTEL_ENVIRONMENT)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_traces_exporter" {
  name        = "${local.ssm_prefix}/secgov/otel_traces_exporter"
  type        = "String"
  value       = var.otel_traces_exporter
  description = "OTel traces exporter protocol (OTEL_TRACES_EXPORTER)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_metrics_exporter" {
  name        = "${local.ssm_prefix}/secgov/otel_metrics_exporter"
  type        = "String"
  value       = var.otel_metrics_exporter
  description = "OTel metrics exporter protocol (OTEL_METRICS_EXPORTER)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_logs_exporter" {
  name        = "${local.ssm_prefix}/secgov/otel_logs_exporter"
  type        = "String"
  value       = var.otel_logs_exporter
  description = "OTel logs exporter protocol (OTEL_LOGS_EXPORTER)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_exporter_otlp_endpoint" {
  name        = "${local.ssm_prefix}/secgov/otel_exporter_otlp_endpoint"
  type        = "String"
  value       = var.otel_exporter_otlp_endpoint
  description = "OTLP gRPC endpoint for all SecGov services (OTEL_EXPORTER_OTLP_ENDPOINT)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_exporter_otlp_protocol" {
  name        = "${local.ssm_prefix}/secgov/otel_exporter_otlp_protocol"
  type        = "String"
  value       = var.otel_exporter_otlp_protocol
  description = "OTLP transport protocol (OTEL_EXPORTER_OTLP_PROTOCOL)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_xray_log_correlation" {
  name        = "${local.ssm_prefix}/secgov/otel_xray_log_correlation"
  type        = "String"
  value       = var.otel_xray_log_correlation
  description = "Enable X-Ray trace ID injection into logs (OTEL_XRAY_LOG_CORRELATION)"
  overwrite   = true

  tags = local.common_tags
}

# =============================================================================
# SecGov PostgreSQL Connection Configuration
# Written for the control-plane-api and maintenance-jobs services.
# POSTGRES_HOST is derived from local.aurora_endpoint (set when enable_audit = true)
# or overridden via var.secgov_postgres_host.
# Sensitive params (password, dsn) use SecureString and are only created when
# the variable is non-empty — set ssm-fail-on-missing: false in the pipeline.
# =============================================================================

# Note: POSTGRES_HOST, POSTGRES_PORT, POSTGRES_DB, POSTGRES_USER, and
# POSTGRES_PASSWORD are sourced from the existing audit module SSM params:
#   /{env}/riai/audit/database_host     (aws_ssm_parameter.audit_database_host)
#   /{env}/riai/audit/database_port     (aws_ssm_parameter.audit_database_port)
#   /{env}/riai/audit/database_name     (aws_ssm_parameter.audit_database_name)
#   /{env}/riai/audit/database_user     (aws_ssm_parameter.audit_database_user)
#   /{env}/riai/audit/database_password (aws_ssm_parameter.audit_database_password)
# These are not duplicated here — the maintenance-jobs pipeline reads them directly.

resource "aws_ssm_parameter" "secgov_postgres_pool_min" {
  name        = "${local.ssm_prefix}/secgov/postgres/pool_min"
  type        = "String"
  value       = var.secgov_postgres_pool_min
  description = "Minimum connection pool size for secgov services (POSTGRES_POOL_MIN)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "secgov_postgres_pool_max" {
  name        = "${local.ssm_prefix}/secgov/postgres/pool_max"
  type        = "String"
  value       = var.secgov_postgres_pool_max
  description = "Maximum connection pool size for secgov services (POSTGRES_POOL_MAX)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "secgov_postgres_table_waivers" {
  name        = "${local.ssm_prefix}/secgov/postgres/table_waivers"
  type        = "String"
  value       = var.secgov_postgres_table_waivers
  description = "PostgreSQL table name for waivers (POSTGRES_TABLE_WAIVERS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "secgov_postgres_table_evidence_packs" {
  name        = "${local.ssm_prefix}/secgov/postgres/table_evidence_packs"
  type        = "String"
  value       = var.secgov_postgres_table_evidence_packs
  description = "PostgreSQL table name for evidence packs (POSTGRES_TABLE_EVIDENCE_PACKS)"
  overwrite   = true

  tags = local.common_tags
}

# =============================================================================
# Kafka SSL Certificate Configuration (SecGov-specific)
# Complement to /kafka/ssl_ca_location written by the Kafka pipeline.
# Only created when non-empty — PLAINTEXT/SASL_PLAINTEXT environments leave
# these blank and rely on ssm-fail-on-missing: false in the pipeline.
# =============================================================================

resource "aws_ssm_parameter" "secgov_kafka_ssl_certificate_location" {
  #checkov:skip=CKV_AWS_337: Module-wide SSM parameters use the AWS-managed key (alias/aws/ssm); CMK adoption tracked for all SecureString params as a future hardening task
  name        = "${local.ssm_prefix}/secgov/kafka/ssl_certificate_location"
  type        = "SecureString"
  value       = var.kafka_ssl_certificate_location != "" ? var.kafka_ssl_certificate_location : "not-configured"
  description = "Client TLS certificate path/PEM for Kafka mTLS (KAFKA_SSL_CERTIFICATE_LOCATION)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "secgov_kafka_ssl_key_location" {
  #checkov:skip=CKV_AWS_337: Module-wide SSM parameters use the AWS-managed key (alias/aws/ssm); CMK adoption tracked for all SecureString params as a future hardening task
  name        = "${local.ssm_prefix}/secgov/kafka/ssl_key_location"
  type        = "SecureString"
  value       = var.kafka_ssl_key_location != "" ? var.kafka_ssl_key_location : "not-configured"
  description = "Client TLS private key path/PEM for Kafka mTLS (KAFKA_SSL_KEY_LOCATION)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "secgov_kafka_ssl_key_password" {
  #checkov:skip=CKV_AWS_337: Module-wide SSM parameters use the AWS-managed key (alias/aws/ssm); CMK adoption tracked for all SecureString params as a future hardening task
  name        = "${local.ssm_prefix}/secgov/kafka/ssl_key_password"
  type        = "SecureString"
  value       = var.kafka_ssl_key_password != "" ? var.kafka_ssl_key_password : "not-configured"
  description = "Password for the Kafka client TLS private key (KAFKA_SSL_KEY_PASSWORD)"
  overwrite   = true

  tags = local.common_tags
}

# =============================================================================
# Maintenance Jobs Configuration
# Parameters consumed by the security-maintenance-jobs Kubernetes Deployment.
# The cron schedule is read by the internal Python APScheduler at pod startup.
# =============================================================================

resource "aws_ssm_parameter" "waiver_expiry_cron_schedule" {
  name        = "${local.ssm_prefix}/secgov/maintenance_jobs/waiver_expiry_cron_schedule"
  type        = "String"
  value       = var.waiver_expiry_cron_schedule
  description = "Cron expression for the internal waiver expiry scheduler (WAIVER_EXPIRY_CRON_SCHEDULE)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "enable_waiver_expiry_scheduler" {
  name        = "${local.ssm_prefix}/secgov/maintenance_jobs/enable_waiver_expiry_scheduler"
  type        = "String"
  value       = var.enable_waiver_expiry_scheduler
  description = "Toggle the waiver expiry scheduler on/off (ENABLE_WAIVER_EXPIRY_SCHEDULER)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "maintenance_jobs_replicas" {
  name        = "${local.ssm_prefix}/secgov/maintenance_jobs/replicas"
  type        = "String"
  value       = tostring(var.maintenance_jobs_replicas)
  description = "Number of maintenance-jobs pod replicas — must be 1 (MAINTENANCE_JOBS_REPLICAS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "maintenance_jobs_resources_requests_cpu" {
  name        = "${local.ssm_prefix}/secgov/maintenance_jobs/requests_cpu"
  type        = "String"
  value       = var.maintenance_jobs_resources.requests_cpu
  description = "CPU request for the maintenance-jobs pod (MAINTENANCE_JOBS_REQUESTS_CPU)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "maintenance_jobs_resources_requests_memory" {
  name        = "${local.ssm_prefix}/secgov/maintenance_jobs/requests_memory"
  type        = "String"
  value       = var.maintenance_jobs_resources.requests_memory
  description = "Memory request for the maintenance-jobs pod (MAINTENANCE_JOBS_REQUESTS_MEMORY)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "maintenance_jobs_resources_limits_cpu" {
  name        = "${local.ssm_prefix}/secgov/maintenance_jobs/limits_cpu"
  type        = "String"
  value       = var.maintenance_jobs_resources.limits_cpu
  description = "CPU limit for the maintenance-jobs pod (MAINTENANCE_JOBS_LIMITS_CPU)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "maintenance_jobs_resources_limits_memory" {
  name        = "${local.ssm_prefix}/secgov/maintenance_jobs/limits_memory"
  type        = "String"
  value       = var.maintenance_jobs_resources.limits_memory
  description = "Memory limit for the maintenance-jobs pod (MAINTENANCE_JOBS_LIMITS_MEMORY)"
  overwrite   = true

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# SecGov Keycloak Realm Outputs (RIAI-2794)
# Published when enable_secgov_realm = true so the Control Plane API and
# Evidence API can discover the OIDC client credentials and issuer URL.
# client_secret is stored as SecureString — never logged or printed in plain text.
# -----------------------------------------------------------------------------

# Generated by GitHub Copilot
resource "aws_ssm_parameter" "secgov_keycloak_realm_name" {
  count = var.enable_secgov_realm ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/keycloak_secgov_realm_name"
  type        = "String"
  value       = module.keycloak_realm[0].realm_name
  description = "Keycloak realm name for SecGov Control Plane (riai-sec)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "secgov_keycloak_client_id" {
  count = var.enable_secgov_realm ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/keycloak_client_id"
  type        = "String"
  value       = module.keycloak_realm[0].client_id
  description = "Keycloak client ID for the SecGov Control Plane backend service (KEYCLOAK_CLIENT_ID)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "secgov_keycloak_client_secret" {
  count = var.enable_secgov_realm ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/keycloak_client_secret"
  type        = "SecureString"
  value       = module.keycloak_realm[0].client_secret
  description = "Keycloak client secret for the SecGov Control Plane backend service (KEYCLOAK_CLIENT_SECRET)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "secgov_keycloak_issuer_url" {
  count = var.enable_secgov_realm ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/keycloak_secgov_issuer_url"
  type        = "String"
  value       = "${local.keycloak_external_url}/realms/${module.keycloak_realm[0].realm_name}"
  description = "Keycloak OIDC issuer URL for SecGov Control Plane JWT validation (KEYCLOAK_ISSUER_URL)"
  overwrite   = true

  tags = local.common_tags
}

# =============================================================================
# OPA Management Consumer — Runtime Configuration
# Consumed by the opa-management Kafka consumer via envsubst in the
# opa-management_build-deploy-opa-management.yml CI/CD pipeline.
# Gated on var.enable_opa_management.
#
# NOTE — intentional SSM path split:
#   Consumer-specific params  → ${local.ssm_prefix}/secgov/opa_management/<param>
#   Shared backend/app params → ${local.ssm_prefix}/opa-management/<param>
# The /secgov/opa_management/ namespace is consumer-only (Kafka sizing, topics,
# log level). The /opa-management/ namespace is shared with the OPA Management
# FastAPI backend (312826_OPA-Management) for GitHub App credentials, auth
# method, and API settings. Keeping them separate avoids accidental cross-service
# parameter reads and mirrors the two-service ownership model.
# =============================================================================

resource "aws_ssm_parameter" "opa_management_log_level" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/opa_management/log_level"
  type        = "String"
  value       = var.opa_management_log_level
  description = "Log level for the OPA Management consumer (LOG_LEVEL)"
  overwrite   = true

  tags = local.common_tags
}

# =============================================================================
# SSM Parameter Store — OPA Management Backend
# =============================================================================
# Application-specific SSM parameters for the OPA Management Backend
# (FastAPI service). Created when enable_opa_management = true.
# Defaults are derived from backend/config/config.py in 312826_OPA-Management.
#
# Parameters that already exist in other modules (Kafka bootstrap servers,
# audit DB credentials, Keycloak URL, etc.) are NOT duplicated here — the
# pipeline reads them directly from their canonical SSM paths.
# =============================================================================

# ── OPA ──────────────────────────────────────────────────────────────────────

resource "aws_ssm_parameter" "opa_mgmt_opa_rules_root" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/opa_rules_root"
  type        = "String"
  value       = var.opa_mgmt_opa_rules_root
  description = "OPA rules root path (OPA_RULES_ROOT)"
  overwrite   = true

  tags = local.common_tags
}

# ── GitHub ───────────────────────────────────────────────────────────────────

resource "aws_ssm_parameter" "opa_mgmt_github_pat" {
  #checkov:skip=CKV_AWS_337: Using AWS-managed SSM key; CMK adoption tracked as future hardening task
  # Only created when a PAT is supplied — not needed when using GitHub App auth.
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/github_pat"
  type        = "SecureString"
  value       = var.opa_mgmt_github_pat
  description = "GitHub Personal Access Token for OPA Management (GITHUB_PAT)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_consumer_replicas" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/opa_management/consumer/replicas"
  type        = "String"
  value       = tostring(var.opa_management_consumer_replicas)
  description = "Number of OPA Management consumer pod replicas (REPLICAS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_github_owner" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/github_owner"
  type        = "String"
  value       = var.opa_mgmt_github_owner
  description = "GitHub organisation/owner for OPA policy repository (GITHUB_OWNER)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_consumer_requests_cpu" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/opa_management/consumer/requests_cpu"
  type        = "String"
  value       = var.opa_management_consumer_requests_cpu
  description = "CPU request for the OPA Management consumer pod (CPU_REQUEST)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_github_repo" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/github_repo"
  type        = "String"
  value       = var.opa_mgmt_github_repo
  description = "GitHub repository name for OPA policies (GITHUB_REPO)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_consumer_limits_cpu" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/opa_management/consumer/limits_cpu"
  type        = "String"
  value       = var.opa_management_consumer_limits_cpu
  description = "CPU limit for the OPA Management consumer pod (CPU_LIMIT)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_github_target_branch" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/github_target_branch"
  type        = "String"
  value       = var.opa_mgmt_github_target_branch != "" ? var.opa_mgmt_github_target_branch : "env/${var.environment_name}"
  description = "Target branch for OPA policy commits (GITHUB_TARGET_BRANCH). Explicit value when set; defaults to env/<environment_name>."
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_consumer_requests_memory" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/opa_management/consumer/requests_memory"
  type        = "String"
  value       = var.opa_management_consumer_requests_memory
  description = "Memory request for the OPA Management consumer pod (MEMORY_REQUEST)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_github_app_id" {
  # Only created when the App ID is supplied via TF_VAR_opa_mgmt_github_app_id.
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/github_app_id"
  type        = "String"
  value       = var.opa_mgmt_github_app_id
  description = "GitHub App ID for OPA Management (GITHUB_APP_ID)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_github_app_id_b64" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/github_app_id_b64"
  type        = "String"
  value       = base64encode(var.opa_mgmt_github_app_id)
  description = "Base64-encoded GitHub App ID — used in Kubernetes Secret data: to avoid YAML integer type coercion (GITHUB_APP_ID_B64)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_consumer_limits_memory" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/opa_management/consumer/limits_memory"
  type        = "String"
  value       = var.opa_management_consumer_limits_memory
  description = "Memory limit for the OPA Management consumer pod (MEMORY_LIMIT)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_github_app_installation_id" {
  # Only created when the installation ID is supplied via TF_VAR_opa_mgmt_github_app_installation_id.
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/github_app_installation_id"
  type        = "String"
  value       = var.opa_mgmt_github_app_installation_id
  description = "GitHub App installation ID (GITHUB_APP_INSTALLATION_ID)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_github_app_installation_id_b64" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/github_app_installation_id_b64"
  type        = "String"
  value       = base64encode(var.opa_mgmt_github_app_installation_id)
  description = "Base64-encoded GitHub App installation ID — used in Kubernetes Secret data: to avoid YAML integer type coercion (GITHUB_APP_INSTALLATION_ID_B64)"
  overwrite   = true

  tags = local.common_tags
}

# --- Kafka consumer settings ---

resource "aws_ssm_parameter" "opa_management_kafka_consumer_topics" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/opa_management/kafka_consumer_topics"
  type        = "String"
  value       = var.opa_management_kafka_consumer_topics
  description = "Comma-separated Kafka topics the OPA Management consumer subscribes to (KAFKA_CONSUMER_TOPICS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_kafka_consumer_group_id" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/opa_management/kafka_consumer_group_id"
  type        = "String"
  value       = var.opa_management_kafka_consumer_group_id
  description = "Kafka consumer group ID for the OPA Management consumer (KAFKA_CONSUMER_GROUP_ID)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_kafka_consumer_auto_offset_reset" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/opa_management/kafka_consumer_auto_offset_reset"
  type        = "String"
  value       = var.opa_management_kafka_consumer_auto_offset_reset
  description = "Kafka auto.offset.reset policy for the OPA Management consumer (KAFKA_CONSUMER_AUTO_OFFSET_RESET)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_kafka_consumer_enable_auto_commit" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/opa_management/kafka_consumer_enable_auto_commit"
  type        = "String"
  value       = var.opa_management_kafka_consumer_enable_auto_commit
  description = "Whether the OPA Management consumer auto-commits offsets (KAFKA_CONSUMER_ENABLE_AUTO_COMMIT)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_kafka_consumer_max_poll_interval_ms" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/opa_management/kafka_consumer_max_poll_interval_ms"
  type        = "String"
  value       = var.opa_management_kafka_consumer_max_poll_interval_ms
  description = "max.poll.interval.ms for the OPA Management consumer (KAFKA_CONSUMER_MAX_POLL_INTERVAL_MS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_kafka_consumer_session_timeout_ms" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/opa_management/kafka_consumer_session_timeout_ms"
  type        = "String"
  value       = var.opa_management_kafka_consumer_session_timeout_ms
  description = "session.timeout.ms for the OPA Management consumer (KAFKA_CONSUMER_SESSION_TIMEOUT_MS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_kafka_consumer_heartbeat_interval_ms" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/opa_management/kafka_consumer_heartbeat_interval_ms"
  type        = "String"
  value       = var.opa_management_kafka_consumer_heartbeat_interval_ms
  description = "heartbeat.interval.ms for the OPA Management consumer (KAFKA_CONSUMER_HEARTBEAT_INTERVAL_MS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_kafka_consumer_poll_timeout_seconds" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/opa_management/kafka_consumer_poll_timeout_seconds"
  type        = "String"
  value       = var.opa_management_kafka_consumer_poll_timeout_seconds
  description = "Poll timeout in seconds for the OPA Management consumer (KAFKA_CONSUMER_POLL_TIMEOUT_SECONDS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_kafka_audit_topic" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/opa_management/kafka_audit_topic"
  type        = "String"
  value       = var.opa_management_kafka_audit_topic
  description = "Kafka topic the OPA Management consumer publishes audit events to (KAFKA_AUDIT_TOPIC)"
  overwrite   = true

  tags = local.common_tags
}

# --- GitHub integration settings ---

# GitHub integration params are now sourced from the canonical /riai/opa-management/ SSM paths
# shared with 312826_OPA-Management (see opa_mgmt_github_* resources above).

resource "aws_ssm_parameter" "opa_mgmt_github_app_jwt_lifetime_seconds" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/github_app_jwt_lifetime_seconds"
  type        = "String"
  value       = var.opa_mgmt_github_app_jwt_lifetime_seconds
  description = "GitHub App JWT lifetime in seconds (GITHUB_APP_JWT_LIFETIME_SECONDS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_github_app_token_refresh_skew_minutes" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/github_app_token_refresh_skew_minutes"
  type        = "String"
  value       = var.opa_mgmt_github_app_token_refresh_skew_minutes
  description = "Minutes before expiry to refresh GitHub App token (GITHUB_APP_TOKEN_REFRESH_SKEW_MINUTES)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_github_app_private_key" {
  #checkov:skip=CKV_AWS_337: Using AWS-managed SSM key; CMK adoption tracked as future hardening task
  # Only created when the private key PEM is supplied via TF_VAR_opa_mgmt_github_app_private_key.
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/github_app_private_key"
  type        = "SecureString"
  value       = var.opa_mgmt_github_app_private_key
  description = "GitHub App private key PEM (GITHUB_APP_PRIVATE_KEY)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_github_app_private_key_b64" {
  #checkov:skip=CKV_AWS_337: Using AWS-managed SSM key; CMK adoption tracked as future hardening task
  # Only created when the private key PEM is supplied (guards against base64encode("") = "" rejection).
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/github_app_private_key_b64"
  type        = "SecureString"
  value       = base64encode(var.opa_mgmt_github_app_private_key)
  description = "Base64-encoded GitHub App private key PEM — single-line for envsubst-safe Kubernetes Secret data field"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_github_auth_method" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/github_auth_method"
  type        = "String"
  value       = var.opa_mgmt_github_auth_method
  description = "GitHub authentication method for OPA Management (GITHUB_AUTH_METHOD)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_github_api_url" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/github_api_url"
  type        = "String"
  value       = var.opa_mgmt_github_api_url
  description = "GitHub API base URL for OPA Management (GITHUB_API_URL)"
  overwrite   = true

  tags = local.common_tags
}

# =============================================================================
# Rate Limiting Configuration (Nginx)
# =============================================================================
# GENERAL_ prefixed rate limiting parameters applied by default to all services.
# Used by the Security API and Control Plane API containers via nginx rate limiting.
# Parameters control both per-minute and per-hour request limits with burst allowance.
# Rate-limited requests receive a 429 (Too Many Requests) response.

resource "aws_ssm_parameter" "general_rate_limit_per_minute" {
  name        = "${local.ssm_prefix}/secgov/general_rate_limit_per_minute"
  type        = "String"
  value       = var.general_rate_limit_per_minute
  description = "General rate limit: max requests per minute per IP. Controls nginx limit_req_zone rate (GENERAL_RATE_LIMIT_PER_MINUTE)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "general_rate_limit_per_hour" {
  name        = "${local.ssm_prefix}/secgov/general_rate_limit_per_hour"
  type        = "String"
  value       = var.general_rate_limit_per_hour
  description = "General rate limit: max requests per hour per IP. Controls nginx limit_req_zone rate (GENERAL_RATE_LIMIT_PER_HOUR)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "general_rate_limit_burst_per_minute" {
  name        = "${local.ssm_prefix}/secgov/general_rate_limit_burst_per_minute"
  type        = "String"
  value       = var.general_rate_limit_burst_per_minute
  description = "General rate limit: burst allowance above per-minute limit. Controls nginx burst parameter (GENERAL_RATE_LIMIT_BURST_PER_MINUTE)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "general_rate_limit_burst_per_hour" {
  name        = "${local.ssm_prefix}/secgov/general_rate_limit_burst_per_hour"
  type        = "String"
  value       = var.general_rate_limit_burst_per_hour
  description = "General rate limit: burst allowance above per-hour limit. Controls nginx burst parameter (GENERAL_RATE_LIMIT_BURST_PER_HOUR)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_github_app_private_key_path" {
  name        = "${local.ssm_prefix}/opa-management/github_app_private_key_path"
  type        = "String"
  value       = var.opa_mgmt_github_app_private_key_path != "" ? var.opa_mgmt_github_app_private_key_path : "not-configured"
  description = "Path to GitHub App private key file inside the container (GITHUB_APP_PRIVATE_KEY_PATH)"
  overwrite   = true

  tags = local.common_tags
}

# ── Keycloak (OPA Management–specific) ───────────────────────────────────────

resource "aws_ssm_parameter" "opa_mgmt_keycloak_redirect_uri" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/keycloak_redirect_uri"
  type        = "String"
  value       = "${trimsuffix(local.environment_base_url, "/")}/api/opa-management/auth/callback"
  description = "OIDC redirect URI for OPA Management login (KEYCLOAK_REDIRECT_URI)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_keycloak_scopes" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/keycloak_scopes"
  type        = "String"
  value       = var.opa_mgmt_keycloak_scopes
  description = "OIDC scopes requested during login (KEYCLOAK_SCOPES)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_keycloak_idp_hint" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/keycloak_idp_hint"
  type        = "String"
  value       = var.opa_mgmt_keycloak_idp_hint
  description = "Keycloak IDP hint to skip login screen (KEYCLOAK_IDP_HINT)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_keycloak_frontend_url" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/keycloak_frontend_url"
  type        = "String"
  value       = "${trimsuffix(local.environment_base_url, "/")}/opa-management/"
  description = "Frontend URL for post-login redirect (KEYCLOAK_FRONTEND_URL)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_cookie_secure" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/cookie_secure"
  type        = "String"
  value       = var.opa_mgmt_cookie_secure
  description = "Set Secure flag on auth cookies (COOKIE_SECURE)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_auth_cookie_name" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/auth_cookie_name"
  type        = "String"
  value       = var.opa_mgmt_auth_cookie_name
  description = "Name of the authentication cookie (AUTH_COOKIE_NAME)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_session_secret" {
  #checkov:skip=CKV_AWS_337: Using AWS-managed SSM key; CMK adoption tracked as future hardening task
  # Only created when a session secret is supplied via TF_VAR_opa_mgmt_session_secret.
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/session_secret"
  type        = "SecureString"
  value       = var.opa_mgmt_session_secret
  description = "Session middleware secret key (SESSION_SECRET)"
  overwrite   = true

  tags = local.common_tags
}

# ── Decision API ─────────────────────────────────────────────────────────────

resource "aws_ssm_parameter" "opa_mgmt_decision_api_timeout_seconds" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/decision_api_timeout_seconds"
  type        = "String"
  value       = var.opa_mgmt_decision_api_timeout_seconds
  description = "HTTP timeout in seconds for Decision API calls (DECISION_API_TIMEOUT_SECONDS)"
  overwrite   = true

  tags = local.common_tags
}

# ── PostgreSQL (OPA Management–specific) ─────────────────────────────────────

resource "aws_ssm_parameter" "opa_mgmt_postgres_schema" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/postgres_schema"
  type        = "String"
  value       = var.opa_mgmt_postgres_schema
  description = "PostgreSQL schema for OPA Management jobs (POSTGRES_SCHEMA)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_postgres_table_opa_management_jobs" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/postgres_table_opa_management_jobs"
  type        = "String"
  value       = var.opa_mgmt_postgres_table_opa_management_jobs
  description = "PostgreSQL table for OPA Management jobs (POSTGRES_TABLE_OPA_MANAGEMENT_JOBS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_postgres_dsn" {
  #checkov:skip=CKV_AWS_337: Using AWS-managed SSM key; CMK adoption tracked as future hardening task
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/postgres_dsn"
  type        = "SecureString"
  value       = var.opa_mgmt_postgres_dsn != "" ? var.opa_mgmt_postgres_dsn : local.opa_mgmt_postgres_dsn_constructed
  description = "Full PostgreSQL DSN override (POSTGRES_DSN)"
  overwrite   = true

  tags = local.common_tags
}

# ── Kafka (OPA Management–specific overrides) ───────────────────────────────

resource "aws_ssm_parameter" "opa_mgmt_kafka_security_protocol" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/kafka_security_protocol"
  type        = "String"
  value       = var.kafka_security_protocol
  description = "Kafka security protocol for OPA Management (KAFKA_SECURITY_PROTOCOL)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_kafka_sasl_mechanism" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/kafka_sasl_mechanism"
  type        = "String"
  value       = var.kafka_sasl_mechanism
  description = "Kafka SASL mechanism for OPA Management (KAFKA_SASL_MECHANISM)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_kafka_ssl_ca_location" {
  count = var.enable_opa_management && var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/kafka_ssl_ca_location"
  type        = "String"
  value       = data.aws_ssm_parameter.kafka_ssl_ca_location[0].value
  description = "Kafka SSL CA certificate location for OPA Management (KAFKA_SSL_CA_LOCATION)"
  overwrite   = true

  tags = local.common_tags
}

# ── Pod Resources & Scaling ──────────────────────────────────────────────────
# Separated by component: backend and web (frontend)

# Backend resources
resource "aws_ssm_parameter" "opa_management_backend_requests_cpu" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/backend_requests_cpu"
  type        = "String"
  value       = var.opa_management_backend_resources.requests_cpu
  description = "CPU request for OPA Management backend pods (OPA_MANAGEMENT_BACKEND_REQUESTS_CPU)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_backend_requests_memory" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/backend_requests_memory"
  type        = "String"
  value       = var.opa_management_backend_resources.requests_memory
  description = "Memory request for OPA Management backend pods (OPA_MANAGEMENT_BACKEND_REQUESTS_MEMORY)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_backend_limits_cpu" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/backend_limits_cpu"
  type        = "String"
  value       = var.opa_management_backend_resources.limits_cpu
  description = "CPU limit for OPA Management backend pods (OPA_MANAGEMENT_BACKEND_LIMITS_CPU)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_backend_limits_memory" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/backend_limits_memory"
  type        = "String"
  value       = var.opa_management_backend_resources.limits_memory
  description = "Memory limit for OPA Management backend pods (OPA_MANAGEMENT_BACKEND_LIMITS_MEMORY)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_backend_replicas" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/backend_replicas"
  type        = "String"
  value       = tostring(var.opa_management_backend_replicas)
  description = "Number of OPA Management backend pod replicas (OPA_MANAGEMENT_BACKEND_REPLICAS)"
  overwrite   = true

  tags = local.common_tags
}

# Web (Frontend) resources
resource "aws_ssm_parameter" "opa_management_web_requests_cpu" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/web_requests_cpu"
  type        = "String"
  value       = var.opa_management_web_resources.requests_cpu
  description = "CPU request for OPA Management web (frontend) pods (OPA_MANAGEMENT_WEB_REQUESTS_CPU)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_web_requests_memory" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/web_requests_memory"
  type        = "String"
  value       = var.opa_management_web_resources.requests_memory
  description = "Memory request for OPA Management web (frontend) pods (OPA_MANAGEMENT_WEB_REQUESTS_MEMORY)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_web_limits_cpu" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/web_limits_cpu"
  type        = "String"
  value       = var.opa_management_web_resources.limits_cpu
  description = "CPU limit for OPA Management web (frontend) pods (OPA_MANAGEMENT_WEB_LIMITS_CPU)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_web_limits_memory" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/web_limits_memory"
  type        = "String"
  value       = var.opa_management_web_resources.limits_memory
  description = "Memory limit for OPA Management web (frontend) pods (OPA_MANAGEMENT_WEB_LIMITS_MEMORY)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_management_web_replicas" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/web_replicas"
  type        = "String"
  value       = tostring(var.opa_management_web_replicas)
  description = "Number of OPA Management web (frontend) pod replicas (OPA_MANAGEMENT_WEB_REPLICAS)"
  overwrite   = true

  tags = local.common_tags
}


# ── Kafka Signal Topics (OPA Management backend) ─────────────────────────────

resource "aws_ssm_parameter" "opa_mgmt_kafka_signal_create" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/kafka_signal_create"
  type        = "String"
  value       = var.opa_mgmt_kafka_signal_create
  description = "Kafka topic name for OPA policy create signals (KAFKA_SIGNAL_CREATE)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_kafka_signal_update" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/kafka_signal_update"
  type        = "String"
  value       = var.opa_mgmt_kafka_signal_update
  description = "Kafka topic name for OPA policy update signals (KAFKA_SIGNAL_UPDATE)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "opa_mgmt_kafka_signal_manage_workspace" {
  count = var.enable_opa_management ? 1 : 0

  name        = "${local.ssm_prefix}/opa-management/kafka_signal_manage_workspace"
  type        = "String"
  value       = var.opa_mgmt_kafka_signal_manage_workspace
  description = "Kafka topic name for OPA workspace management signals (KAFKA_SIGNAL_MANAGE_WORKSPACE)"
  overwrite   = true

  tags = local.common_tags
}
