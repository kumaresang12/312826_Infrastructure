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
    var.enable_canvas ? "canvas" : "",
    var.enable_control_tower ? "control-tower" : "",
    var.enable_enterprise_memory ? "enterprise-memory" : "",
    var.enable_integration_hub ? "integration-hub" : "",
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
# Canvas Outputs (conditional)
# =============================================================================

output "canvas_enabled" {
  description = "Whether Canvas is enabled"
  value       = var.enable_canvas
}

output "canvas_url" {
  description = "Canvas application URL"
  value       = var.enable_canvas ? module.canvas[0].canvas_url : null
}

output "canvas_keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Canvas"
  value       = var.enable_canvas ? module.canvas[0].keycloak_issuer_url : null
  sensitive   = true
}

# =============================================================================
# Control Tower Outputs (conditional)
# =============================================================================

output "control_tower_enabled" {
  description = "Whether Control Tower is enabled"
  value       = var.enable_control_tower
}

output "control_tower_url" {
  description = "Control Tower application URL"
  value       = var.enable_control_tower ? module.control_tower[0].control_tower_url : null
}

output "control_tower_keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Control Tower"
  value       = var.enable_control_tower ? module.control_tower[0].keycloak_issuer_url : null
  sensitive   = true
}

# =============================================================================
# Enterprise Memory Outputs (conditional)
# =============================================================================

output "enterprise_memory_enabled" {
  description = "Whether Enterprise Memory is enabled"
  value       = var.enable_enterprise_memory
}

output "enterprise_memory_url" {
  description = "Enterprise Memory application URL"
  value       = var.enable_enterprise_memory ? module.enterprise_memory[0].enterprise_memory_url : null
}

output "enterprise_memory_keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Enterprise Memory"
  value       = var.enable_enterprise_memory ? module.enterprise_memory[0].keycloak_issuer_url : null
  sensitive   = true
}

# =============================================================================
# Integration Hub Outputs (conditional)
# =============================================================================

output "integration_hub_enabled" {
  description = "Whether Integration Hub is enabled"
  value       = var.enable_integration_hub
}

output "integration_hub_url" {
  description = "Integration Hub application URL"
  value       = var.enable_integration_hub ? module.integration_hub[0].integration_hub_url : null
}

output "integration_hub_keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Integration Hub"
  value       = var.enable_integration_hub ? module.integration_hub[0].keycloak_issuer_url : null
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

# =============================================================================
# Product Manager Roles (for no-OIDC user provisioning)
# =============================================================================

output "product_manager_roles" {
  description = "Keycloak realm role names for product manager provisioning when no external OIDC is configured. Null for disabled products."
  value = {
    canvas            = var.enable_canvas ? module.canvas[0].product_manager_role_name : null
    integration_hub   = var.enable_integration_hub ? module.integration_hub[0].product_manager_role_name : null
    enterprise_memory = var.enable_enterprise_memory ? module.enterprise_memory[0].product_manager_role_name : null
    control_tower     = var.enable_control_tower ? module.control_tower[0].product_manager_role_name : null
    marketplace       = var.enable_marketplace ? module.marketplace[0].product_manager_role_name : null
  }
}
