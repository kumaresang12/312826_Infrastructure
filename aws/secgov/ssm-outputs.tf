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
# Control Plane API — Environment-Specific Variables
# The kustomization base patch injects 4 env vars via envsubst at deploy time.
# CI/CD reads each from its authoritative SSM path — no republishing needed:
#
#   KEYCLOAK_URL        ← /${env}/riai/secgov/keycloak_url
#                          (aws_ssm_parameter.keycloak_url above)
#   KEYCLOAK_REALM      ← /${env}/riai/secgov/keycloak_realm_name
#                          (aws_ssm_parameter.keycloak_realm_name above)
#   OPA_URL             ← /${env}/riai/opa/endpoint
#                          (OPA pipeline — data.aws_ssm_parameter.opa_endpoint)
#   KAFKA_BOOTSTRAP_SERVERS ← below (secgov-scoped convenience copy)
# =============================================================================

# Kafka bootstrap servers
# Source: Kafka pipeline (aws/kafka/ssm-outputs.tf → /${env}/riai/kafka/bootstrap_servers)
# Value format: kafka-cluster-kafka-bootstrap.kafka.svc.cluster.local:9092
resource "aws_ssm_parameter" "control_plane_api_kafka_bootstrap_servers" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_bootstrap_servers"
  type        = "String"
  value       = data.aws_ssm_parameter.kafka_bootstrap_servers[0].value
  description = "Kafka bootstrap servers for control-plane-api (KAFKA_BOOTSTRAP_SERVERS env var)"
  overwrite   = true

  tags = local.common_tags
}

# =============================================================================
# Control Plane API — Full Application Environment Variables
# One SSM parameter per env var in k8s/base/deployment.yaml.
# CI/CD reads these and passes them as environment substitution variables to
# `kustomize build | envsubst | kubectl apply` so no values are hardcoded in
# the K8s manifests or kustomization overlays.
# Path convention: /${environment_name}/riai/secgov/control_plane_api/<VAR_NAME_lower>
# =============================================================================

# ── General ──────────────────────────────────────────────────────────────────

resource "aws_ssm_parameter" "control_plane_api_pythonunbuffered" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/pythonunbuffered"
  type        = "String"
  value       = var.control_plane_api_pythonunbuffered
  description = "Disable Python output buffering in the control-plane-api container (PYTHONUNBUFFERED)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_log_level" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/log_level"
  type        = "String"
  value       = var.control_plane_api_log_level
  description = "Application log level for the control-plane-api (LOG_LEVEL)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_opa_authz_policy" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/opa_authz_policy"
  type        = "String"
  value       = var.control_plane_api_opa_authz_policy
  description = "OPA policy path used for authorisation decisions (OPA_AUTHZ_POLICY)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_opa_policy_version" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/opa_policy_version"
  type        = "String"
  value       = var.control_plane_api_opa_policy_version
  description = "OPA policy schema version declared in decision requests (OPA_POLICY_VERSION)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_cors_origins" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/cors_origins"
  type        = "String"
  value       = var.control_plane_api_cors_origins
  description = "JSON array of allowed CORS origins for the control-plane-api (CORS_ORIGINS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_enable_security_headers" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/enable_security_headers"
  type        = "String"
  value       = var.control_plane_api_enable_security_headers
  description = "Toggle security response headers in the control-plane-api (ENABLE_SECURITY_HEADERS)"
  overwrite   = true

  tags = local.common_tags
}

# ── Kafka ─────────────────────────────────────────────────────────────────────

resource "aws_ssm_parameter" "control_plane_api_kafka_serialization" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_serialization"
  type        = "String"
  value       = var.control_plane_api_kafka_serialization
  description = "Kafka message serialization format for the control-plane-api (KAFKA_SERIALIZATION)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_schema_registry_url" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_schema_registry_url"
  type        = "String"
  value       = var.control_plane_api_kafka_schema_registry_url
  description = "Schema Registry URL used by the control-plane-api (KAFKA_SCHEMA_REGISTRY_URL)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_security_protocol" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_security_protocol"
  type        = "String"
  # Source from the kafka pipeline's SSM output — single source of truth.
  # aws/kafka/ssm-outputs.tf writes /${env}/riai/kafka/security_protocol;
  # secgov reads it via data.aws_ssm_parameter.kafka_security_protocol.
  value       = data.aws_ssm_parameter.kafka_security_protocol[0].value
  description = "Kafka security protocol for the control-plane-api producer (KAFKA_SECURITY_PROTOCOL)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_sasl_mechanism" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_sasl_mechanism"
  type        = "String"
  # kafka pipeline does not publish sasl_mechanism to SSM, so we own it here.
  value       = var.kafka_sasl_mechanism
  description = "SASL mechanism for the control-plane-api Kafka producer (KAFKA_SASL_MECHANISM)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_sasl_username" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_sasl_username"
  type        = "String"
  value       = var.kafka_sasl_username
  description = "SASL username for the control-plane-api Kafka producer (KAFKA_SASL_USERNAME)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_sasl_password" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_sasl_password"
  type        = "SecureString"
  value       = var.enable_kafka_user ? random_password.secgov_kafka_sasl_password[0].result : "plaintext-no-password-needed"
  description = "SASL password for the control-plane-api Kafka producer (KAFKA_SASL_PASSWORD)"
  overwrite   = true

  tags = local.common_tags
}

# ── Kafka Producer ────────────────────────────────────────────────────────────

resource "aws_ssm_parameter" "control_plane_api_kafka_producer_enable_idempotence" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_producer_enable_idempotence"
  type        = "String"
  value       = var.control_plane_api_kafka_producer_enable_idempotence
  description = "Enable idempotent Kafka producer in the control-plane-api (KAFKA_PRODUCER_ENABLE_IDEMPOTENCE)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_producer_acks" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_producer_acks"
  type        = "String"
  value       = var.control_plane_api_kafka_producer_acks
  description = "Kafka producer acknowledgement mode for the control-plane-api (KAFKA_PRODUCER_ACKS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_producer_retries" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_producer_retries"
  type        = "String"
  value       = var.control_plane_api_kafka_producer_retries
  description = "Number of producer retries on transient failures (KAFKA_PRODUCER_RETRIES)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_producer_retry_backoff_ms" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_producer_retry_backoff_ms"
  type        = "String"
  value       = var.control_plane_api_kafka_producer_retry_backoff_ms
  description = "Backoff in ms between Kafka producer retries (KAFKA_PRODUCER_RETRY_BACKOFF_MS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_producer_linger_ms" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_producer_linger_ms"
  type        = "String"
  value       = var.control_plane_api_kafka_producer_linger_ms
  description = "Linger time in ms before the Kafka producer sends a batch (KAFKA_PRODUCER_LINGER_MS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_producer_batch_size" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_producer_batch_size"
  type        = "String"
  value       = var.control_plane_api_kafka_producer_batch_size
  description = "Maximum bytes per Kafka producer batch (KAFKA_PRODUCER_BATCH_SIZE)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_producer_compression_type" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_producer_compression_type"
  type        = "String"
  value       = var.control_plane_api_kafka_producer_compression_type
  description = "Compression algorithm used by the Kafka producer (KAFKA_PRODUCER_COMPRESSION_TYPE)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_producer_flush_timeout_seconds" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_producer_flush_timeout_seconds"
  type        = "String"
  value       = var.control_plane_api_kafka_producer_flush_timeout_seconds
  description = "Seconds to wait when flushing the producer buffer on shutdown (KAFKA_PRODUCER_FLUSH_TIMEOUT_SECONDS)"
  overwrite   = true

  tags = local.common_tags
}

# ── Kafka Topics ──────────────────────────────────────────────────────────────

resource "aws_ssm_parameter" "control_plane_api_kafka_audit_topic" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_audit_topic"
  type        = "String"
  value       = local.kafka_topic_definitions["secgov-audit-events"].topic_name
  description = "Kafka topic name for SecGov audit events (KAFKA_AUDIT_TOPIC)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_topic_traces" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_topic_traces"
  type        = "String"
  value       = var.control_plane_api_kafka_topic_traces
  description = "Kafka topic name for OTel trace events (KAFKA_TOPIC_TRACES)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_topic_logs" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_topic_logs"
  type        = "String"
  value       = var.control_plane_api_kafka_topic_logs
  description = "Kafka topic name for OTel log events (KAFKA_TOPIC_LOGS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_topic_metrics" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_topic_metrics"
  type        = "String"
  value       = var.control_plane_api_kafka_topic_metrics
  description = "Kafka topic name for OTel metric events (KAFKA_TOPIC_METRICS)"
  overwrite   = true

  tags = local.common_tags
}

# ── Kafka Decision Audit ──────────────────────────────────────────────────────

resource "aws_ssm_parameter" "control_plane_api_kafka_decision_audit_service" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_decision_audit_service"
  type        = "String"
  value       = var.control_plane_api_kafka_decision_audit_service
  description = "Logical service name stamped on decision audit events (KAFKA_DECISION_AUDIT_SERVICE)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_decision_audit_event_version" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_decision_audit_event_version"
  type        = "String"
  value       = var.control_plane_api_kafka_decision_audit_event_version
  description = "Schema version for decision audit events (KAFKA_DECISION_AUDIT_EVENT_VERSION)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_kafka_decision_audit_event_type_base" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/kafka_decision_audit_event_type_base"
  type        = "String"
  value       = var.control_plane_api_kafka_decision_audit_event_type_base
  description = "Base event type string for decision audit events (KAFKA_DECISION_AUDIT_EVENT_TYPE_BASE)"
  overwrite   = true

  tags = local.common_tags
}

# ── OpenTelemetry ─────────────────────────────────────────────────────────────

resource "aws_ssm_parameter" "control_plane_api_otel_enabled" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/otel_enabled"
  type        = "String"
  value       = var.control_plane_api_otel_enabled
  description = "Master switch for the OTel SDK in the control-plane-api (OTEL_ENABLED)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_otel_service_name" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/otel_service_name"
  type        = "String"
  value       = var.control_plane_api_otel_service_name
  description = "OTel service name reported to the collector (OTEL_SERVICE_NAME)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_otel_environment" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/otel_environment"
  type        = "String"
  value       = var.environment_name
  description = "Deployment environment tag sent with all OTel telemetry (OTEL_ENVIRONMENT)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_otel_traces_exporter" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/otel_traces_exporter"
  type        = "String"
  value       = var.control_plane_api_otel_traces_exporter
  description = "OTel traces exporter protocol for the control-plane-api (OTEL_TRACES_EXPORTER)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_otel_metrics_exporter" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/otel_metrics_exporter"
  type        = "String"
  value       = var.control_plane_api_otel_metrics_exporter
  description = "OTel metrics exporter protocol for the control-plane-api (OTEL_METRICS_EXPORTER)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_otel_logs_exporter" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/otel_logs_exporter"
  type        = "String"
  value       = var.control_plane_api_otel_logs_exporter
  description = "OTel logs exporter protocol for the control-plane-api (OTEL_LOGS_EXPORTER)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_otel_exporter_otlp_endpoint" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/otel_exporter_otlp_endpoint"
  type        = "String"
  value       = var.control_plane_api_otel_exporter_otlp_endpoint
  description = "OTLP gRPC endpoint the control-plane-api sends telemetry to (OTEL_EXPORTER_OTLP_ENDPOINT)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_otel_exporter_otlp_protocol" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/otel_exporter_otlp_protocol"
  type        = "String"
  value       = var.control_plane_api_otel_exporter_otlp_protocol
  description = "OTLP transport protocol used by the control-plane-api (OTEL_EXPORTER_OTLP_PROTOCOL)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "control_plane_api_otel_xray_log_correlation" {
  name        = "${local.ssm_prefix}/secgov/control_plane_api/otel_xray_log_correlation"
  type        = "String"
  value       = var.control_plane_api_otel_xray_log_correlation
  description = "Enable X-Ray trace ID injection into logs for the control-plane-api (OTEL_XRAY_LOG_CORRELATION)"
  overwrite   = true

  tags = local.common_tags
}

# =============================================================================
# OTel Consumer — Kafka Topic References
# =============================================================================
# Domi's otel-consumer reads from these Kafka topics (Kafka → ADOT bridge).
# The workflow should map:
#   KAFKA_TOPIC_TRACES   ← /${env}/riai/secgov/otel_consumer/kafka_topic_traces
#   KAFKA_TOPIC_LOGS     ← /${env}/riai/secgov/otel_consumer/kafka_topic_logs
#   KAFKA_TOPIC_METRICS  ← /${env}/riai/secgov/otel_consumer/kafka_topic_metrics
#   OTEL_EXPORTER_OTLP_ENDPOINT ← /${env}/riai/otel/otlp_endpoint  (already exists)
#   KEYCLOAK_REALM       ← /${env}/riai/secgov/keycloak_realm_name  (already exists)
#   NOTE: workflow currently uses /riai/keycloak/realm — must be corrected.
# =============================================================================

resource "aws_ssm_parameter" "otel_consumer_kafka_topic_traces" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/otel_consumer/kafka_topic_traces"
  type        = "String"
  value       = "otel-traces"
  description = "Kafka topic the otel-consumer reads OTel trace spans from (KAFKA_TOPIC_TRACES)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_consumer_kafka_topic_logs" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/otel_consumer/kafka_topic_logs"
  type        = "String"
  value       = "otel-logs"
  description = "Kafka topic the otel-consumer reads OTel log records from (KAFKA_TOPIC_LOGS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_consumer_kafka_topic_metrics" {
  count = var.enable_kafka_topics ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/otel_consumer/kafka_topic_metrics"
  type        = "String"
  value       = "otel-metrics"
  description = "Kafka topic the otel-consumer reads OTel metric data from (KAFKA_TOPIC_METRICS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_consumer_otlp_endpoint" {
  count = var.enable_otel_monitoring ? 1 : 0

  name        = "${local.ssm_prefix}/secgov/otel_consumer/otlp_endpoint"
  type        = "String"
  value       = module.otel_monitoring[0].adot_otlp_endpoint
  description = "OTLP gRPC endpoint the otel-consumer forwards signals to (OTEL_EXPORTER_OTLP_ENDPOINT)"
  overwrite   = true

  tags = local.common_tags
}

# =============================================================================
# OTel Consumer — OTel SDK Configuration
# =============================================================================

resource "aws_ssm_parameter" "otel_consumer_otel_enabled" {
  name        = "${local.ssm_prefix}/secgov/otel_consumer/otel_enabled"
  type        = "String"
  value       = var.otel_consumer_otel_enabled
  description = "Enable OTel instrumentation in the otel-consumer (OTEL_ENABLED)"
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

resource "aws_ssm_parameter" "otel_consumer_otel_environment" {
  name        = "${local.ssm_prefix}/secgov/otel_consumer/otel_environment"
  type        = "String"
  value       = var.environment_name
  description = "OTel deployment environment for the otel-consumer (OTEL_ENVIRONMENT)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_consumer_otel_traces_exporter" {
  name        = "${local.ssm_prefix}/secgov/otel_consumer/otel_traces_exporter"
  type        = "String"
  value       = var.otel_consumer_otel_traces_exporter
  description = "OTel traces exporter for the otel-consumer (OTEL_TRACES_EXPORTER)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_consumer_otel_metrics_exporter" {
  name        = "${local.ssm_prefix}/secgov/otel_consumer/otel_metrics_exporter"
  type        = "String"
  value       = var.otel_consumer_otel_metrics_exporter
  description = "OTel metrics exporter for the otel-consumer (OTEL_METRICS_EXPORTER)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_consumer_otel_logs_exporter" {
  name        = "${local.ssm_prefix}/secgov/otel_consumer/otel_logs_exporter"
  type        = "String"
  value       = var.otel_consumer_otel_logs_exporter
  description = "OTel logs exporter for the otel-consumer (OTEL_LOGS_EXPORTER)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_consumer_otel_exporter_otlp_protocol" {
  name        = "${local.ssm_prefix}/secgov/otel_consumer/otel_exporter_otlp_protocol"
  type        = "String"
  value       = var.otel_consumer_otel_exporter_otlp_protocol
  description = "OTLP transport protocol for the otel-consumer (OTEL_EXPORTER_OTLP_PROTOCOL)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_consumer_otel_xray_log_correlation" {
  name        = "${local.ssm_prefix}/secgov/otel_consumer/otel_xray_log_correlation"
  type        = "String"
  value       = var.otel_consumer_otel_xray_log_correlation
  description = "Enable X-Ray trace ID injection into logs for the otel-consumer (OTEL_XRAY_LOG_CORRELATION)"
  overwrite   = true

  tags = local.common_tags
}

# =============================================================================
# OTel Consumer — Application Environment Variables
# One SSM parameter per env var in k8s/base/deployment.yaml.
# Defaults match the hard-coded values in the manifest; override per-environment
# via the otel_consumer_* variables in the corresponding tfvars file.
# Path convention: /${environment_name}/riai/secgov/otel_consumer/<VAR_NAME_lower>
# =============================================================================

# ── General ──────────────────────────────────────────────────────────────────

resource "aws_ssm_parameter" "otel_consumer_pythonunbuffered" {
  name        = "${local.ssm_prefix}/secgov/otel_consumer/pythonunbuffered"
  type        = "String"
  value       = var.otel_consumer_pythonunbuffered
  description = "Disable Python output buffering in the otel-consumer container (PYTHONUNBUFFERED)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_consumer_log_level" {
  name        = "${local.ssm_prefix}/secgov/otel_consumer/log_level"
  type        = "String"
  value       = var.otel_consumer_log_level
  description = "Application log level for the otel-consumer (LOG_LEVEL)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_consumer_opa_authz_policy" {
  name        = "${local.ssm_prefix}/secgov/otel_consumer/opa_authz_policy"
  type        = "String"
  value       = var.otel_consumer_opa_authz_policy
  description = "OPA policy path used for authorisation decisions by the otel-consumer (OPA_AUTHZ_POLICY)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_consumer_opa_policy_version" {
  name        = "${local.ssm_prefix}/secgov/otel_consumer/opa_policy_version"
  type        = "String"
  value       = var.otel_consumer_opa_policy_version
  description = "OPA policy schema version declared in decision requests (OPA_POLICY_VERSION)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_consumer_cors_origins" {
  name        = "${local.ssm_prefix}/secgov/otel_consumer/cors_origins"
  type        = "String"
  value       = var.otel_consumer_cors_origins
  description = "JSON array of allowed CORS origins for the otel-consumer (CORS_ORIGINS)"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "otel_consumer_enable_security_headers" {
  name        = "${local.ssm_prefix}/secgov/otel_consumer/enable_security_headers"
  type        = "String"
  value       = var.otel_consumer_enable_security_headers
  description = "Toggle security response headers in the otel-consumer (ENABLE_SECURITY_HEADERS)"
  overwrite   = true

  tags = local.common_tags
}
