# =============================================================================
# Outputs for Integration Hub Submodule
# =============================================================================

output "integration_hub_url" {
  description = "Integration Hub application URL"
  value       = local.integration_hub_external_url
}

output "keycloak_client_id" {
  description = "Keycloak client ID for Integration Hub"
  value       = keycloak_openid_client.integration_hub.client_id
}

output "keycloak_client_uuid" {
  description = "Keycloak client internal UUID"
  value       = keycloak_openid_client.integration_hub.id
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
  description = "Keycloak OIDC issuer URL for Integration Hub"
  value       = "${var.keycloak_external_url}/realms/${var.keycloak_realm_name}"
  sensitive   = true
}

# SSM Parameter paths
output "ssm_client_id_path" {
  description = "SSM parameter path for Integration Hub Keycloak client ID"
  value       = aws_ssm_parameter.integration_hub_client_id.name
}

output "ssm_keycloak_realm_path" {
  description = "SSM parameter path for Integration Hub Keycloak realm"
  value       = aws_ssm_parameter.integration_hub_keycloak_realm.name
}

output "ssm_keycloak_url_path" {
  description = "SSM parameter path for Integration Hub Keycloak URL"
  value       = aws_ssm_parameter.integration_hub_keycloak_url.name
}

# =============================================================================
# Product Manager Role (for no-OIDC user provisioning)
# =============================================================================

output "product_manager_role_name" {
  description = "Keycloak realm role name for Integration Hub product managers (used for no-OIDC fallback provisioning)"
  value       = keycloak_role.integration_hub_admin.name
}

