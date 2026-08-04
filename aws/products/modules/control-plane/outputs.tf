# =============================================================================
# Outputs for Control Plane Submodule
# =============================================================================

output "control_plane_url" {
  description = "Control Plane web application URL"
  value       = local.control_plane_external_url
}

output "keycloak_client_id" {
  description = "Keycloak client ID for Control Plane web"
  value       = keycloak_openid_client.control_plane_web.client_id
}

output "keycloak_client_uuid" {
  description = "Keycloak client internal UUID for Control Plane web"
  value       = keycloak_openid_client.control_plane_web.id
}

output "keycloak_backend_client_id" {
  description = "Keycloak client ID for Control Plane Backend"
  value       = keycloak_openid_client.control_plane_backend.client_id
}

output "keycloak_backend_client_uuid" {
  description = "Keycloak client internal UUID for Control Plane Backend"
  value       = keycloak_openid_client.control_plane_backend.id
}

output "keycloak_backend_service_account_user_id" {
  description = "Keycloak service account user ID for Control Plane Backend client"
  value       = keycloak_openid_client.control_plane_backend.service_account_user_id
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
  description = "Keycloak OIDC issuer URL for Control Plane"
  value       = "${var.keycloak_external_url}/realms/${var.keycloak_realm_name}"
  sensitive   = true
}

# Role ID outputs (for cross-product integration)
output "control_plane_web_manager_role_id" {
  description = "Keycloak role ID for control-plane-web-core manager"
  value       = keycloak_role.control_plane_manager.id
}

output "control_plane_web_viewer_role_id" {
  description = "Keycloak role ID for control-plane-web-core viewer"
  value       = keycloak_role.control_plane_viewer.id
}

output "control_plane_backend_manager_role_id" {
  description = "Keycloak role ID for control-plane-backend-core manager"
  value       = keycloak_role.control_plane_backend_manager.id
}

output "control_plane_backend_viewer_role_id" {
  description = "Keycloak role ID for control-plane-backend-core viewer"
  value       = keycloak_role.control_plane_backend_viewer.id
}

# SSM Parameter paths
output "ssm_client_id_path" {
  description = "SSM parameter path for Control Plane Keycloak client ID"
  value       = aws_ssm_parameter.control_plane_client_id.name
}

output "ssm_backend_client_id_path" {
  description = "SSM parameter path for Control Plane Backend Keycloak client ID"
  value       = aws_ssm_parameter.control_plane_backend_client_id.name
}

output "ssm_backend_client_secret_path" {
  description = "SSM parameter path for Control Plane Backend Keycloak client secret"
  value       = aws_ssm_parameter.control_plane_backend_client_secret.name
}

output "ssm_keycloak_realm_path" {
  description = "SSM parameter path for Control Plane Keycloak realm"
  value       = aws_ssm_parameter.control_plane_keycloak_realm.name
}

output "ssm_keycloak_url_path" {
  description = "SSM parameter path for Control Plane Keycloak URL"
  value       = aws_ssm_parameter.control_plane_keycloak_url.name
}

# =============================================================================
# Control Plane Module Aurora Database Outputs
# =============================================================================

output "controlplane_db_namespace" {
  description = "Kubernetes namespace where Control Plane DB is deployed"
  value       = kubernetes_namespace.controlplane_db.metadata[0].name
}

output "ssm_controlplane_db_user_paths" {
  description = "SSM parameter paths for Control Plane database usernames (by logical key)"
  value       = { for k, v in aws_ssm_parameter.controlplane_db_user : k => v.name }
}

output "ssm_controlplane_db_password_paths" {
  description = "SSM parameter paths for Control Plane database passwords (by logical key)"
  value       = { for k, v in aws_ssm_parameter.controlplane_db_password : k => v.name }
  sensitive   = true
}

output "ssm_controlplane_db_name_paths" {
  description = "SSM parameter paths for Control Plane database names (by logical key)"
  value       = { for k, v in aws_ssm_parameter.controlplane_db_name : k => v.name }
}

output "controlplane_database_names" {
  description = "Control Plane database names by logical key"
  value       = { for k, v in local.controlplane_databases_resolved : k => v.database_name }
  sensitive   = true
}

output "controlplane_database_host" {
  description = "Control Plane database host (Aurora endpoint)"
  value       = var.aurora_endpoint
  sensitive   = true
}

output "controlplane_database_port" {
  description = "Control Plane database port"
  value       = var.postgresql_port
  sensitive   = true
}

output "controlplane_database_users" {
  description = "Control Plane database usernames by logical key"
  value       = { for k, v in local.controlplane_databases_resolved : k => v.db_user }
  sensitive   = true
}

output "controlplane_database_passwords" {
  description = "Control Plane database passwords by logical key"
  value       = { for k, v in local.controlplane_databases_resolved : k => v.db_password }
  sensitive   = true
}

output "controlplane_database_urls" {
  description = "Control Plane database connection URLs by logical key"
  value = {
    for k, v in local.controlplane_databases_resolved :
    k => "postgresql://${v.db_user}:${v.db_password}@${var.aurora_endpoint}:${var.postgresql_port}/${v.database_name}?sslmode=${var.postgresql_ssl_mode}"
  }
  sensitive = true
}
