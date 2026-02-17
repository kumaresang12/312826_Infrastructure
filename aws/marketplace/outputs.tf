# =============================================================================
# Outputs for Marketplace Module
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
# Keycloak Client Outputs
# =============================================================================

output "keycloak_client_id" {
  description = "Keycloak client ID for Marketplace"
  value       = keycloak_openid_client.marketplace.client_id
}

output "keycloak_realm" {
  description = "Keycloak realm name"
  value       = local.keycloak_realm_name
}

output "keycloak_url" {
  description = "Keycloak external URL"
  value       = local.keycloak_external_url
  sensitive   = true
}

output "keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Marketplace"
  value       = "${local.keycloak_external_url}/realms/${local.keycloak_realm_name}"
  sensitive   = true
}

# =============================================================================
# SSM Parameter Paths
# =============================================================================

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
# URL Outputs
# =============================================================================

output "marketplace_url" {
  description = "Marketplace application URL"
  value       = local.marketplace_external_url
}
