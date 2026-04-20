# =============================================================================
# TimescaleDB Deployment Outputs
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where TimescaleDB is deployed"
  value       = kubernetes_namespace.timescaledb.metadata[0].name
}

# =============================================================================
# Service Outputs
# =============================================================================

output "timescaledb_endpoint" {
  description = "TimescaleDB internal service endpoint"
  value       = "timescaledb.${kubernetes_namespace.timescaledb.metadata[0].name}.svc.cluster.local:${var.timescaledb_service_port}"
}

output "timescaledb_host" {
  description = "TimescaleDB internal service host"
  value       = "timescaledb.${kubernetes_namespace.timescaledb.metadata[0].name}.svc.cluster.local"
}

output "timescaledb_port" {
  description = "TimescaleDB service port"
  value       = var.timescaledb_service_port
}

output "timescaledb_database_name" {
  description = "TimescaleDB default database name"
  value       = var.timescaledb_database_name
}

# =============================================================================
# Credential Outputs (sensitive)
# =============================================================================

output "timescaledb_username" {
  description = "TimescaleDB admin username"
  value       = random_pet.timescaledb_username.id
  sensitive   = true
}

output "timescaledb_password" {
  description = "TimescaleDB admin password"
  value       = random_password.timescaledb_password.result
  sensitive   = true
}

# =============================================================================
# Configuration Outputs
# =============================================================================

output "environment_name" {
  description = "Environment name"
  value       = var.environment_name
}

output "environment_type" {
  description = "Environment type (sandbox, development, production)"
  value       = var.environment_type
}
