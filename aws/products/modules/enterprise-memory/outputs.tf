# =============================================================================
# Outputs for Enterprise Memory Submodule
# =============================================================================

output "enterprise_memory_url" {
  description = "Enterprise Memory application URL"
  value       = local.enterprise_memory_external_url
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
  description = "Keycloak OIDC issuer URL for Enterprise Memory"
  value       = "${var.keycloak_external_url}/realms/${var.keycloak_realm_name}"
  sensitive   = true
}

# TODO: Add more outputs as resources are created
# output "keycloak_client_id" {
#   description = "Keycloak client ID for Enterprise Memory"
#   value       = keycloak_openid_client.enterprise_memory.client_id
# }
