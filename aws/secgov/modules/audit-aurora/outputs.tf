# =============================================================================
# Audit Sub-Module Outputs
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where Audit is deployed"
  value       = kubernetes_namespace.audit.metadata[0].name
}

output "audit_database_name" {
  description = "Audit database name"
  value       = var.audit_database_name
  sensitive   = true
}

output "audit_database_host" {
  description = "Audit database host (Aurora endpoint)"
  value       = var.aurora_endpoint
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
  value       = "postgresql://${var.audit_db_user}:${local.audit_db_password}@${var.aurora_endpoint}:${var.postgresql_port}/${var.audit_database_name}?sslmode=${var.postgresql_ssl_mode}"
  sensitive   = true
}
