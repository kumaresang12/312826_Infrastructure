# =============================================================================
# Outputs for Enterprise Memory Submodule
# =============================================================================

output "enterprise_memory_url" {
  description = "Enterprise Memory application URL"
  value       = local.enterprise_memory_external_url
}

output "keycloak_client_id" {
  description = "Keycloak client ID for Enterprise Memory"
  value       = keycloak_openid_client.enterprise_memory.client_id
}

output "keycloak_client_uuid" {
  description = "Keycloak client internal UUID"
  value       = keycloak_openid_client.enterprise_memory.id
}

output "keycloak_realm" {
  description = "Keycloak realm name"
  value       = var.keycloak_realm_name
}

output "keycloak_url" {
  description = "Keycloak external URL"
  value       = var.keycloak_external_url
  sensitive   = true
}

output "keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Enterprise Memory"
  value       = "${var.keycloak_external_url}/realms/${var.keycloak_realm_name}"
  sensitive   = true
}

# SSM Parameter paths
output "ssm_client_id_path" {
  description = "SSM parameter path for Enterprise Memory Keycloak client ID"
  value       = aws_ssm_parameter.enterprise_memory_client_id.name
}

output "ssm_keycloak_realm_path" {
  description = "SSM parameter path for Enterprise Memory Keycloak realm"
  value       = aws_ssm_parameter.enterprise_memory_keycloak_realm.name
}

output "ssm_keycloak_url_path" {
  description = "SSM parameter path for Enterprise Memory Keycloak URL"
  value       = aws_ssm_parameter.enterprise_memory_keycloak_url.name
}

output "keycloak_backend_client_id" {
  description = "Keycloak client ID (string) for the Enterprise Memory Backend client"
  value       = keycloak_openid_client.enterprise_memory_backend.client_id
}

# =============================================================================
# Enterprise Memory Module Aurora Database Outputs
# =============================================================================

output "enterprisememory_db_namespace" {
  description = "Kubernetes namespace where Enterprise Memory DB is deployed"
  value       = kubernetes_namespace.enterprisememory_db.metadata[0].name
}

output "ssm_enterprisememory_db_user_paths" {
  description = "SSM parameter paths for Enterprise Memory database usernames (by logical key)"
  value       = { for k, v in aws_ssm_parameter.enterprisememory_db_user : k => v.name }
}

output "ssm_enterprisememory_db_password_paths" {
  description = "SSM parameter paths for Enterprise Memory database passwords (by logical key)"
  value       = { for k, v in aws_ssm_parameter.enterprisememory_db_password : k => v.name }
  sensitive   = true
}

output "ssm_enterprisememory_db_name_paths" {
  description = "SSM parameter paths for Enterprise Memory database names (by logical key)"
  value       = { for k, v in aws_ssm_parameter.enterprisememory_db_name : k => v.name }
}

output "enterprisememory_database_names" {
  description = "Enterprise Memory database names by logical key"
  value       = { for k, v in local.enterprisememory_databases_resolved : k => v.database_name }
  sensitive   = true
}

output "enterprisememory_database_host" {
  description = "Enterprise Memory database host (Aurora endpoint)"
  value       = var.aurora_endpoint
  sensitive   = true
}

output "enterprisememory_database_port" {
  description = "Enterprise Memory database port"
  value       = var.postgresql_port
  sensitive   = true
}

output "enterprisememory_database_users" {
  description = "Enterprise Memory database usernames by logical key"
  value       = { for k, v in local.enterprisememory_databases_resolved : k => v.db_user }
  sensitive   = true
}

output "enterprisememory_database_passwords" {
  description = "Enterprise Memory database passwords by logical key"
  value       = { for k, v in local.enterprisememory_databases_resolved : k => v.db_password }
  sensitive   = true
}

output "enterprise_memory_backend_manager_role_id" {
  description = "Keycloak role ID for Enterprise Memory Backend manager role"
  value       = keycloak_role.enterprise_memory_backend_manager.id
}

output "enterprise_memory_backend_viewer_role_id" {
  description = "Keycloak role ID for Enterprise Memory Backend viewer role"
  value       = keycloak_role.enterprise_memory_backend_viewer.id
}

output "enterprisememory_database_urls" {
  description = "Enterprise Memory database connection URLs by logical key"
  value = {
    for k, v in local.enterprisememory_databases_resolved :
    k => "postgresql://${v.db_user}:${v.db_password}@${var.aurora_endpoint}:${var.postgresql_port}/${v.database_name}?sslmode=${var.postgresql_ssl_mode}"
  }
  sensitive = true
}

output "enterprise_memory_manager_role_id" {
  description = "Keycloak role ID for enterprise-memory-web-core manager"
  value       = keycloak_role.enterprise_memory_manager.id
}

output "enterprise_memory_viewer_role_id" {
  description = "Keycloak role ID for enterprise-memory-web-core viewer"
  value       = keycloak_role.enterprise_memory_viewer.id
}

output "enterprise_memory_backend_manager_role_id" {
  description = "Keycloak role ID for enterprise-memory-backend-core manager"
  value       = keycloak_role.enterprise_memory_backend_manager.id
}

output "enterprise_memory_backend_viewer_role_id" {
  description = "Keycloak role ID for enterprise-memory-backend-core viewer"
  value       = keycloak_role.enterprise_memory_backend_viewer.id
}
