# =============================================================================
# Outputs for Marketplace Submodule
# =============================================================================

output "marketplace_url" {
  description = "Marketplace application URL"
  value       = local.marketplace_external_url
}

output "keycloak_client_id" {
  description = "Keycloak client ID for Marketplace"
  value       = keycloak_openid_client.marketplace.client_id
}

output "keycloak_client_uuid" {
  description = "Keycloak client internal UUID"
  value       = keycloak_openid_client.marketplace.id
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
  description = "Keycloak OIDC issuer URL for Marketplace"
  value       = "${var.keycloak_external_url}/realms/${var.keycloak_realm_name}"
  sensitive   = true
}

# SSM Parameter paths
output "ssm_client_id_path" {
  description = "SSM parameter path for Marketplace Keycloak client ID"
  value       = aws_ssm_parameter.marketplace_client_id.name
}

output "ssm_keycloak_realm_path" {
  description = "SSM parameter path for Marketplace Keycloak realm"
  value       = aws_ssm_parameter.marketplace_keycloak_realm.name
}

output "ssm_keycloak_url_path" {
  description = "SSM parameter path for Marketplace Keycloak URL"
  value       = aws_ssm_parameter.marketplace_keycloak_url.name
}

# =============================================================================
# Product Manager Role (for no-OIDC user provisioning)
# =============================================================================

output "product_manager_role_name" {
  description = "Keycloak realm role name for Marketplace product managers (used for no-OIDC fallback provisioning)"
  value       = keycloak_role.marketplace_admin.name
}

