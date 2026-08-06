# =============================================================================
# Outputs for Control Tower Submodule
# =============================================================================

output "control_tower_url" {
  description = "Control Tower application URL"
  value       = local.control_tower_external_url
}

output "keycloak_client_id" {
  description = "Keycloak client ID for Control Tower"
  value       = keycloak_openid_client.control_tower.client_id
}

output "keycloak_client_uuid" {
  description = "Keycloak client internal UUID"
  value       = keycloak_openid_client.control_tower.id
}

output "keycloak_backend_client_id" {
  description = "Keycloak client ID for Control Tower Backend client"
  value       = keycloak_openid_client.control_tower_backend.client_id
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
  description = "Keycloak OIDC issuer URL for Control Tower"
  value       = "${var.keycloak_external_url}/realms/${var.keycloak_realm_name}"
  sensitive   = true
}

# SSM Parameter paths
output "ssm_client_id_path" {
  description = "SSM parameter path for Control Tower Keycloak client ID"
  value       = aws_ssm_parameter.control_tower_client_id.name
}

output "ssm_keycloak_realm_path" {
  description = "SSM parameter path for Control Tower Keycloak realm"
  value       = aws_ssm_parameter.control_tower_keycloak_realm.name
}

output "ssm_keycloak_url_path" {
  description = "SSM parameter path for Control Tower Keycloak URL"
  value       = aws_ssm_parameter.control_tower_keycloak_url.name
}

# =============================================================================
# Control Tower Module Aurora Database Outputs
# =============================================================================

output "controltower_db_namespace" {
  description = "Kubernetes namespace where Control Tower DB is deployed"
  value       = kubernetes_namespace.controltower_db.metadata[0].name
}

output "ssm_controltower_db_user_paths" {
  description = "SSM parameter paths for Control Tower database usernames (by logical key)"
  value       = { for k, v in aws_ssm_parameter.controltower_db_user : k => v.name }
}

output "ssm_controltower_db_password_paths" {
  description = "SSM parameter paths for Control Tower database passwords (by logical key)"
  value       = { for k, v in aws_ssm_parameter.controltower_db_password : k => v.name }
  sensitive   = true
}

output "ssm_controltower_db_name_paths" {
  description = "SSM parameter paths for Control Tower database names (by logical key)"
  value       = { for k, v in aws_ssm_parameter.controltower_db_name : k => v.name }
}

output "controltower_database_names" {
  description = "Control Tower database names by logical key"
  value       = { for k, v in local.controltower_databases_resolved : k => v.database_name }
  sensitive   = true
}

output "controltower_database_host" {
  description = "Control Tower database host (Aurora endpoint)"
  value       = var.aurora_endpoint
  sensitive   = true
}

output "controltower_database_port" {
  description = "Control Tower database port"
  value       = var.postgresql_port
  sensitive   = true
}

output "controltower_database_users" {
  description = "Control Tower database usernames by logical key"
  value       = { for k, v in local.controltower_databases_resolved : k => v.db_user }
  sensitive   = true
}

output "controltower_database_passwords" {
  description = "Control Tower database passwords by logical key"
  value       = { for k, v in local.controltower_databases_resolved : k => v.db_password }
  sensitive   = true
}

output "controltower_database_urls" {
  description = "Control Tower database connection URLs by logical key"
  value = {
    for k, v in local.controltower_databases_resolved :
    k => "postgresql://${v.db_user}:${v.db_password}@${var.aurora_endpoint}:${var.postgresql_port}/${v.database_name}?sslmode=${var.postgresql_ssl_mode}"
  }
  sensitive = true
}

output "control_tower_manager_role_id" {
  description = "Keycloak role ID for control-tower-web-core manager"
  value       = keycloak_role.control_tower_manager.id
}

output "control_tower_viewer_role_id" {
  description = "Keycloak role ID for control-tower-web-core viewer"
  value       = keycloak_role.control_tower_viewer.id
}

output "control_tower_backend_manager_role_id" {
  description = "Keycloak role ID for control-tower-backend-core manager"
  value       = keycloak_role.control_tower_backend_manager.id
}

output "control_tower_backend_viewer_role_id" {
  description = "Keycloak role ID for control-tower-backend-core viewer"
  value       = keycloak_role.control_tower_backend_viewer.id
}