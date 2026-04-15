# =============================================================================
# Keycloak Tenant Sub-Module Outputs
# =============================================================================

output "realm_name" {
  description = "Name of the created Keycloak realm"
  value       = keycloak_realm.tenant.realm
}

output "realm_id" {
  description = "Internal Keycloak ID of the created realm"
  value       = keycloak_realm.tenant.id
}

output "marketplace_backend_core_client_id" {
  description = "Client ID of marketplace-backend-core"
  value       = keycloak_openid_client.marketplace_backend_core.client_id
}

output "marketplace_web_core_client_id" {
  description = "Client ID of marketplace-web-core"
  value       = keycloak_openid_client.marketplace_web_core.client_id
}

output "canvas_backend_core_client_id" {
  description = "Client ID of canvas-backend-core"
  value       = keycloak_openid_client.canvas_backend_core.client_id
}

output "canvas_web_core_client_id" {
  description = "Client ID of canvas-web-core"
  value       = keycloak_openid_client.canvas_web_core.client_id
}
