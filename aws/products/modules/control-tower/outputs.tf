# =============================================================================
# Outputs for Control Tower Submodule
# =============================================================================

output "control_tower_url" {
  description = "Control Tower application URL"
  value       = local.control_tower_external_url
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

# TODO: Add more outputs as resources are created
# output "keycloak_client_id" {
#   description = "Keycloak client ID for Control Tower"
#   value       = keycloak_openid_client.control_tower.client_id
# }
