# =============================================================================
# Outputs for UMP Submodule
# =============================================================================

output "ump_url" {
  description = "UMP application URL"
  value       = local.ump_external_url
}

output "keycloak_client_id" {
  description = "Keycloak client ID for UMP"
  value       = keycloak_openid_client.ump.client_id
}

output "keycloak_client_uuid" {
  description = "Keycloak client internal UUID"
  value       = keycloak_openid_client.ump.id
}

output "keycloak_backend_client_id" {
  description = "Keycloak client ID (string) for UMP Backend"
  value       = keycloak_openid_client.ump_backend.client_id
}

output "keycloak_backend_client_uuid" {
  description = "Keycloak client internal UUID for UMP Backend"
  value       = keycloak_openid_client.ump_backend.id
}

output "ump_backend_manager_role_id" {
  description = "Keycloak role ID for UMP Backend manager role"
  value       = keycloak_role.ump_backend_manager.id
}

output "ump_backend_viewer_role_id" {
  description = "Keycloak role ID for UMP Backend viewer role"
  value       = keycloak_role.ump_backend_viewer.id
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
  description = "Keycloak OIDC issuer URL for UMP"
  value       = "${var.keycloak_external_url}/realms/${var.keycloak_realm_name}"
  sensitive   = true
}

# SSM Parameter paths
output "ssm_client_id_path" {
  description = "SSM parameter path for UMP Keycloak client ID"
  value       = aws_ssm_parameter.ump_client_id.name
}

output "ssm_keycloak_realm_path" {
  description = "SSM parameter path for UMP Keycloak realm"
  value       = aws_ssm_parameter.ump_keycloak_realm.name
}

output "ssm_keycloak_url_path" {
  description = "SSM parameter path for UMP Keycloak URL"
  value       = aws_ssm_parameter.ump_keycloak_url.name
}

output "ump_manager_role_id" {
  description = "Keycloak role ID for ump-web-core manager"
  value       = keycloak_role.ump_manager.id
}

output "ump_viewer_role_id" {
  description = "Keycloak role ID for ump-web-core viewer"
  value       = keycloak_role.ump_viewer.id
}

output "ump_backend_manager_role_id" {
  description = "Keycloak role ID for ump-backend-core manager"
  value       = keycloak_role.ump_backend_manager.id
}

output "ump_backend_viewer_role_id" {
  description = "Keycloak role ID for ump-backend-core viewer"
  value       = keycloak_role.ump_backend_viewer.id
}
