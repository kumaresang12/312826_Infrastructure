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
