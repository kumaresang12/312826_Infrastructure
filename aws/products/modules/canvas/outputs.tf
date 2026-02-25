# =============================================================================
# Outputs for Canvas Submodule
# =============================================================================

output "keycloak_client_id" {
  description = "Keycloak client ID for Canvas"
  value       = keycloak_openid_client.canvas.client_id
}

output "keycloak_client_uuid" {
  description = "Keycloak client internal UUID"
  value       = keycloak_openid_client.canvas.id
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
  description = "Keycloak OIDC issuer URL for Canvas"
  value       = "${var.keycloak_external_url}/realms/${var.keycloak_realm_name}"
  sensitive   = true
}

output "canvas_url" {
  description = "Canvas application URL"
  value       = local.canvas_external_url
}

# SSM Parameter paths
output "ssm_client_id_path" {
  description = "SSM parameter path for Canvas Keycloak client ID"
  value       = aws_ssm_parameter.marketplace_client_id.name
}

output "ssm_keycloak_realm_path" {
  description = "SSM parameter path for Canvas Keycloak realm"
  value       = aws_ssm_parameter.canvas_keycloak_realm.name
}

output "ssm_keycloak_url_path" {
  description = "SSM parameter path for Canvas Keycloak URL"
  value       = aws_ssm_parameter.canvas_keycloak_url.name
}
