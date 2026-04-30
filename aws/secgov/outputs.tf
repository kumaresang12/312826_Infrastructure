# =============================================================================
# SecGov Module Outputs
# =============================================================================

output "s3_bucket_name" {
  description = "S3 bucket name for Evidence API"
  value       = var.enable_s3 ? module.s3[0].bucket_name : null
}

output "s3_bucket_arn" {
  description = "S3 bucket ARN for Evidence API"
  value       = var.enable_s3 ? module.s3[0].bucket_arn : null
}

output "irsa_role_arn" {
  description = "IAM Role ARN for IRSA (EKS pod access to S3)"
  value       = var.enable_s3 ? module.s3[0].irsa_role_arn : null
}

output "irsa_role_name" {
  description = "IAM Role name for IRSA (EKS pod access to S3)"
  value       = var.enable_s3 ? module.s3[0].irsa_role_name : null
}

output "service_account_name" {
  description = "Kubernetes ServiceAccount name for the Evidence API"
  value       = var.enable_s3 ? module.s3[0].service_account_name : null
}

output "namespace" {
  description = "Kubernetes namespace for the Evidence API"
  value       = var.enable_s3 ? module.s3[0].namespace : null
}

output "keycloak_realm_name" {
  description = "Name of the created Keycloak tenant realm (null when enable_tenant_setup = false)"
  value       = var.enable_tenant_setup ? module.keycloak_tenant[0].realm_name : null
}

output "keycloak_url" {
  description = "Keycloak external URL for the Evidence API (null when enable_tenant_setup = false)"
  value       = var.enable_tenant_setup ? local.keycloak_external_url : null
  sensitive   = true
}

output "keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Evidence API token validation (null when enable_tenant_setup = false)"
  value       = var.enable_tenant_setup ? "${local.keycloak_external_url}/realms/${module.keycloak_tenant[0].realm_name}" : null
  sensitive   = true
}

# =============================================================================
# OTel Monitoring Outputs (null when enable_otel_monitoring = false)
# =============================================================================

output "otel_adot_otlp_endpoint" {
  description = "OTLP gRPC endpoint of the ADOT Collector (use in app OTel SDK config)"
  value       = var.enable_otel_monitoring ? module.otel_monitoring[0].adot_otlp_endpoint : null
}

output "otel_adot_namespace" {
  description = "Kubernetes namespace where the ADOT Collector is deployed"
  value       = var.enable_otel_monitoring ? module.otel_monitoring[0].adot_namespace : null
}

output "otel_adot_irsa_role_arn" {
  description = "IAM Role ARN for the ADOT Collector IRSA"
  value       = var.enable_otel_monitoring ? module.otel_monitoring[0].adot_irsa_role_arn : null
}

output "otel_sns_topic_arn" {
  description = "SNS topic ARN for OTel monitoring alarm notifications"
  value       = var.enable_otel_monitoring ? module.otel_monitoring[0].sns_topic_arn : null
}

output "otel_cloudwatch_metric_namespace" {
  description = "CloudWatch custom metric namespace for audit consumer pipeline"
  value       = var.enable_otel_monitoring ? module.otel_monitoring[0].cloudwatch_metric_namespace : null
}

output "otel_application_log_group" {
  description = "CloudWatch log group name for all application logs"
  value       = var.enable_otel_monitoring ? module.otel_monitoring[0].application_log_group : null
}

output "kafka_topics" {
  description = "Kafka topics provisioned for SecGov"
  value       = var.enable_kafka_topics ? [for topic in values(local.kafka_topic_definitions) : topic.topic_name] : []
}

output "kafka_consumer_groups" {
  description = "Consumer groups for SecGov Kafka access"
  value       = var.enable_kafka_topics ? local.secgov_consumer_groups : []
}

output "kafka_sasl_username" {
  description = "Kafka SASL username for SecGov"
  value       = var.enable_kafka_topics ? var.kafka_sasl_username : null
}

output "kafka_ssm_parameters" {
  description = "SSM parameter paths for SecGov Kafka connection and credentials"
  value = var.enable_kafka_topics ? {
    bootstrap_servers = try(data.aws_ssm_parameter.kafka_bootstrap_servers[0].name, null)
    security_protocol = try(data.aws_ssm_parameter.kafka_security_protocol[0].name, null)
    ssl_ca_location   = try(data.aws_ssm_parameter.kafka_ssl_ca_location[0].name, null)
    sasl_username     = try(aws_ssm_parameter.secgov_kafka_sasl_username[0].name, null)
    sasl_password     = try(aws_ssm_parameter.secgov_kafka_sasl_password[0].name, null)
    audit_topic       = try(aws_ssm_parameter.secgov_kafka_audit_topic_name[0].name, null)
    decision_topic    = try(aws_ssm_parameter.secgov_kafka_decision_audit_topic_name[0].name, null)
  } : null
}

# =============================================================================
# Audit Outputs
# =============================================================================

output "audit_namespace" {
  description = "Kubernetes namespace where Audit is deployed"
  value       = var.enable_audit ? module.audit_aurora[0].namespace : null
}

output "audit_database_name" {
  description = "Audit database name"
  value       = var.enable_audit ? module.audit_aurora[0].audit_database_name : null
  sensitive   = true
}

output "audit_database_host" {
  description = "Audit database host (Aurora endpoint)"
  value       = var.enable_audit ? module.audit_aurora[0].audit_database_host : null
  sensitive   = true
}

output "audit_database_port" {
  description = "Audit database port"
  value       = var.enable_audit ? module.audit_aurora[0].audit_database_port : null
  sensitive   = true
}

output "audit_database_user" {
  description = "Audit database username"
  value       = var.enable_audit ? module.audit_aurora[0].audit_database_user : null
  sensitive   = true
}

output "audit_database_password" {
  description = "Audit database password"
  value       = var.enable_audit ? module.audit_aurora[0].audit_database_password : null
  sensitive   = true
}

output "audit_database_url" {
  description = "Audit database connection URL"
  value       = var.enable_audit ? module.audit_aurora[0].audit_database_url : null
  sensitive   = true
}
