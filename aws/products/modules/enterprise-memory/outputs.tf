# =============================================================================
# Outputs for Enterprise Memory Submodule
# =============================================================================

output "enterprise_memory_url" {
  description = "Enterprise Memory application URL"
  value       = local.enterprise_memory_external_url
}

output "keycloak_client_id" {
  description = "Keycloak client ID for Enterprise Memory"
  value       = keycloak_openid_client.enterprise_memory.client_id
}

output "keycloak_client_uuid" {
  description = "Keycloak client internal UUID"
  value       = keycloak_openid_client.enterprise_memory.id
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

# SSM Parameter paths
output "ssm_client_id_path" {
  description = "SSM parameter path for Enterprise Memory Keycloak client ID"
  value       = aws_ssm_parameter.enterprise_memory_client_id.name
}

output "ssm_keycloak_realm_path" {
  description = "SSM parameter path for Enterprise Memory Keycloak realm"
  value       = aws_ssm_parameter.enterprise_memory_keycloak_realm.name
}

output "ssm_keycloak_url_path" {
  description = "SSM parameter path for Enterprise Memory Keycloak URL"
  value       = aws_ssm_parameter.enterprise_memory_keycloak_url.name
}

output "keycloak_backend_client_id" {
  description = "Keycloak client ID (string) for the Enterprise Memory Backend client"
  value       = keycloak_openid_client.enterprise_memory_backend.client_id
}

output "keycloak_backend_audience_scope_name" {
  description = "Name of the dedicated client scope that adds enterprise-memory-backend-core as audience"
  value       = keycloak_openid_client_scope.enterprise_memory_backend_audience.name
}

