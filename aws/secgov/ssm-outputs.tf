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
  value       = random_password.secgov_kafka_sasl_password[0].result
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
