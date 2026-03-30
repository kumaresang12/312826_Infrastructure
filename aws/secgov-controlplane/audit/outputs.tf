# =============================================================================
# Audit Deployment Outputs
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where Audit is deployed"
  value       = kubernetes_namespace.audit.metadata[0].name
}

# =============================================================================
# Database Configuration Outputs
# =============================================================================

output "audit_database_name" {
  description = "Audit database name"
  value       = var.audit_database_name
  sensitive   = true
}

output "audit_database_host" {
  description = "Audit database host (Aurora endpoint)"
  value       = local.aurora_endpoint
  sensitive   = true
}

output "audit_database_port" {
  description = "Audit database port"
  value       = var.postgresql_port
  sensitive   = true
}

output "audit_database_user" {
  description = "Audit database username"
  value       = var.audit_db_user
  sensitive   = true
}

output "audit_database_password" {
  description = "Audit database password"
  value       = local.audit_db_password
  sensitive   = true
}

output "audit_database_url" {
  description = "Audit database connection URL"
  value       = "postgresql://${var.audit_db_user}:${local.audit_db_password}@${local.aurora_endpoint}:${var.postgresql_port}/${var.audit_database_name}?sslmode=${var.postgresql_ssl_mode}"
  sensitive   = true
}

# =============================================================================
# Environment Outputs
# =============================================================================

output "environment_name" {
  description = "Environment name"
  value       = var.environment_name
}

output "environment_type" {
  description = "Environment type (sandbox, development, production)"
  value       = var.environment_type
}

# =============================================================================
# SSM Parameter Paths
# =============================================================================

output "ssm_parameter_paths" {
  description = "SSM parameter paths for audit configuration"
  value = {
    namespace         = "${local.ssm_prefix}/audit/namespace"
    database_name     = "${local.ssm_prefix}/audit/database_name"
    database_host     = "${local.ssm_prefix}/audit/database_host"
    database_port     = "${local.ssm_prefix}/audit/database_port"
    database_user     = "${local.ssm_prefix}/audit/database_user"
    database_password = "${local.ssm_prefix}/audit/database_password"
    database_url      = "${local.ssm_prefix}/audit/database_url"
  }
}
