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
    var.enable_canvas_ide ? "canvas-ide" : "",
    var.enable_control_tower ? "control-tower" : "",
    var.enable_enterprise_memory ? "enterprise-memory" : "",
    var.enable_integration_hub ? "integration-hub" : "",
    var.enable_ump ? "ump" : "",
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
# Canvas IDE Outputs (conditional)
# =============================================================================

output "canvas_ide_enabled" {
  description = "Whether Canvas IDE is enabled"
  value       = var.enable_canvas_ide
}

output "canvas_ide_vscode_uploads_bucket" {
  description = "S3 bucket name for Canvas IDE VSCode uploads"
  value       = var.enable_canvas_ide ? module.canvas_ide[0].vscode_uploads_bucket : null
}

output "canvas_ide_irsa_role_arn" {
  description = "IAM role ARN for Canvas IDE IRSA"
  value       = var.enable_canvas_ide ? module.canvas_ide[0].irsa_role_arn : null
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
# UMP Outputs (conditional)
# =============================================================================

output "ump_enabled" {
  description = "Whether UMP is enabled"
  value       = var.enable_ump
}

output "ump_url" {
  description = "UMP application URL"
  value       = var.enable_ump ? module.ump[0].ump_url : null
}

output "ump_keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for UMP"
  value       = var.enable_ump ? module.ump[0].keycloak_issuer_url : null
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
# Canvas Module Aurora Database Outputs
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where Canvas is deployed"
  value       = kubernetes_namespace.canvas.metadata[0].name
}

output "canvas_database_names" {
  description = "Canvas database names by logical key"
  value       = { for k, v in local.canvas_databases_resolved : k => v.database_name }
  sensitive   = true
}

output "canvas_database_host" {
  description = "Canvas database host (Aurora endpoint)"
  value       = var.aurora_endpoint
  sensitive   = true
}

output "canvas_database_port" {
  description = "Canvas database port"
  value       = var.postgresql_port
  sensitive   = true
}

output "canvas_database_users" {
  description = "Canvas database usernames by logical key"
  value       = { for k, v in local.canvas_databases_resolved : k => v.db_user }
  sensitive   = true
}

output "canvas_database_passwords" {
  description = "Canvas database passwords by logical key"
  value       = { for k, v in local.canvas_databases_resolved : k => v.db_password }
  sensitive   = true
}

output "canvas_database_urls" {
  description = "Canvas database connection URLs by logical key"
  value = {
    for k, v in local.canvas_databases_resolved :
    k => "postgresql://${v.db_user}:${v.db_password}@${var.aurora_endpoint}:${var.postgresql_port}/${v.database_name}?sslmode=${var.postgresql_ssl_mode}"
  }
  sensitive = true
}