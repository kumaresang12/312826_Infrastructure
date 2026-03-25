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
# Product Manager Role (for no-OIDC user provisioning)
# =============================================================================

output "product_manager_role_name" {
  description = "Keycloak realm role name for Control Tower product managers (used for no-OIDC fallback provisioning)"
  value       = keycloak_role.control_tower_admin.name
}

