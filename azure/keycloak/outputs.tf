# =============================================================================
# Keycloak Deployment Outputs (Azure)
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where Keycloak is deployed"
  value       = kubernetes_namespace.keycloak.metadata[0].name
}

output "keycloak_config_name" {
  description = "Name of the Keycloak ConfigMap"
  value       = "keycloak-config"
}

output "keycloak_secret_name" {
  description = "Name of the Keycloak Secret"
  value       = "keycloak-secret"
}

output "keycloak_realm_config_name" {
  description = "Name of the Keycloak Realm ConfigMap"
  value       = "keycloak-realm-config"
}

# =============================================================================
# Service Outputs
# =============================================================================

output "keycloak_endpoint" {
  description = "Keycloak internal service endpoint"
  value       = "keycloak.${kubernetes_namespace.keycloak.metadata[0].name}.svc.cluster.local:${var.keycloak_service_port}"
}

output "keycloak_host" {
  description = "Keycloak internal service host"
  value       = "keycloak.${kubernetes_namespace.keycloak.metadata[0].name}.svc.cluster.local"
}

output "keycloak_port" {
  description = "Keycloak service port"
  value       = var.keycloak_service_port
}

# =============================================================================
# AGIC Ingress Outputs (replaces AWS ALB target group / listener rule)
# =============================================================================

output "ingress_enabled" {
  description = "Whether the AGIC Ingress was created"
  value       = var.enable_ingress
}

output "ingress_name" {
  description = "Name of the AGIC Ingress (null when disabled)"
  value       = var.enable_ingress ? "keycloak" : null
}

# =============================================================================
# Configuration Outputs
# =============================================================================

output "environment_name" {
  description = "Environment name"
  value       = var.environment_name
}

output "environment_type" {
  description = "Environment type (sandbox, development, production)"
  value       = var.environment_type
}

output "keycloak_realm" {
  description = "Keycloak realm name (client alias)"
  value       = var.client_alias
}

# =============================================================================
# Dynamic URL Outputs
# =============================================================================

output "domain_name" {
  description = "Base domain name used for URL construction"
  value       = local.resolved_domain_name
  sensitive   = true
}

output "keycloak_external_url" {
  description = "External URL for Keycloak access (e.g., https://devops03.app-coe.com/keycloak)"
  value       = local.keycloak_external_url
  sensitive   = true
}

output "keycloak_realm_url" {
  description = "Keycloak realm URL for OIDC configuration"
  value       = local.keycloak_realm_url
  sensitive   = true
}

# =============================================================================
# Handover Outputs (for reference)
# =============================================================================

output "key_vault_name" {
  description = "Name of the handover Key Vault used by this deployment"
  value       = var.key_vault_name
}

output "handover_secret_prefix" {
  description = "Key Vault secret-name prefix used for this deployment"
  value       = "${local.kv_prefix}-keycloak"
}
