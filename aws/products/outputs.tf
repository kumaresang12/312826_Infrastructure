# =============================================================================
# Outputs for Products Module
# =============================================================================

output "environment_name" {
  description = "Environment name"
  value       = var.environment_name
}

output "environment_type" {
  description = "Environment type (sandbox, development, production)"
  value       = var.environment_type
}

# =============================================================================
# Enabled Products Summary
# =============================================================================

output "enabled_products" {
  description = "List of enabled products"
  value = compact([
    var.enable_marketplace ? "marketplace" : "",
    # Add more products here as they are added
    # var.enable_analytics ? "analytics" : "",
    # var.enable_reporting ? "reporting" : "",
  ])
}

# =============================================================================
# Marketplace Outputs (conditional)
# =============================================================================

output "marketplace_enabled" {
  description = "Whether Marketplace is enabled"
  value       = var.enable_marketplace
}

output "marketplace_keycloak_client_id" {
  description = "Keycloak client ID for Marketplace"
  value       = var.enable_marketplace ? module.marketplace[0].keycloak_client_id : null
}

output "marketplace_url" {
  description = "Marketplace application URL"
  value       = var.enable_marketplace ? module.marketplace[0].marketplace_url : null
}

output "marketplace_keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Marketplace"
  value       = var.enable_marketplace ? module.marketplace[0].keycloak_issuer_url : null
  sensitive   = true
}

# =============================================================================
# Keycloak Configuration (for reference)
# =============================================================================

output "keycloak_realm" {
  description = "Keycloak realm name"
  value       = local.keycloak_realm_name
  sensitive   = true
}

output "keycloak_url" {
  description = "Keycloak external URL"
  value       = local.keycloak_external_url
  sensitive   = true
}
