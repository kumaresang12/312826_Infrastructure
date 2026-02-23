# =============================================================================
# Outputs for Integration Hub Submodule
# =============================================================================

output "integration_hub_url" {
  description = "Integration Hub application URL"
  value       = local.integration_hub_external_url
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

# TODO: Add more outputs as resources are created
# output "keycloak_client_id" {
#   description = "Keycloak client ID for Integration Hub"
#   value       = keycloak_openid_client.integration_hub.client_id
# }
