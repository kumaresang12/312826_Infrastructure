# =============================================================================
# Outputs for Tools Submodule
# =============================================================================

output "tools_db_namespace" {
  description = "Kubernetes namespace where Tools DB is deployed"
  value       = kubernetes_namespace.tools_db.metadata[0].name
}

output "ssm_tools_db_user_paths" {
  description = "SSM parameter paths for Tools database usernames"
  value       = { for k, v in aws_ssm_parameter.tools_db_user : k => v.name }
}

output "ssm_tools_db_password_paths" {
  description = "SSM parameter paths for Tools database passwords"
  value       = { for k, v in aws_ssm_parameter.tools_db_password : k => v.name }
  sensitive   = true
}

output "ssm_tools_db_name_paths" {
  description = "SSM parameter paths for Tools database names"
  value       = { for k, v in aws_ssm_parameter.tools_db_name : k => v.name }
}

output "tools_database_host" {
  description = "Tools database host (Aurora endpoint)"
  value       = var.aurora_endpoint
  sensitive   = true
}

output "tools_database_port" {
  description = "Tools database port"
  value       = var.postgresql_port
}

output "ssm_tools_backend_client_id_path" {
  description = "SSM path for Tools backend Keycloak client id"
  value       = aws_ssm_parameter.tools_backend_client_id.name
}

output "ssm_tools_backend_client_secret_path" {
  description = "SSM path for Tools backend Keycloak client secret"
  value       = aws_ssm_parameter.tools_backend_client_secret.name
}

output "keycloak_backend_client_id" {
  description = "Keycloak client ID for Tools backend"
  value       = keycloak_openid_client.tools_backend.client_id
}
output "tools_backend_manager_role_id" {
  description = "Keycloak role ID for tools-backend-core manager"
  value       = keycloak_role.tools_backend_manager.id
}

output "tools_backend_viewer_role_id" {
  description = "Keycloak role ID for tools-backend-core viewer"
  value       = keycloak_role.tools_backend_viewer.id
}