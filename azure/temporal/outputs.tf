# =============================================================================
# Temporal Deployment Outputs (Azure)
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where Temporal is deployed"
  value       = kubernetes_namespace.temporal.metadata[0].name
}

output "temporal_frontend_service" {
  description = "Temporal frontend service endpoint"
  value       = "${var.temporal_release_name}-frontend-headless.${kubernetes_namespace.temporal.metadata[0].name}.svc.cluster.local:${var.temporal_frontend_port}"
}

output "temporal_web_endpoint" {
  description = "Temporal Web UI service endpoint"
  value       = "${var.temporal_release_name}-web.${kubernetes_namespace.temporal.metadata[0].name}.svc.cluster.local:${var.temporal_web_port}"
}

output "helm_release_status" {
  description = "Status of the Temporal Helm release"
  value       = helm_release.temporal.status
}

output "helm_release_version" {
  description = "Version of the deployed Temporal Helm chart"
  value       = helm_release.temporal.version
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
  value       = var.enable_ingress ? "temporal-web" : null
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

output "temporal_release_name" {
  description = "Temporal Helm release name"
  value       = var.temporal_release_name
}

# =============================================================================
# Keycloak Client Outputs
# =============================================================================

output "keycloak_client_id" {
  description = "Keycloak client ID for Temporal"
  value       = keycloak_openid_client.temporal.client_id
}

output "keycloak_client_secret_kv_name" {
  description = "Key Vault secret name holding the Temporal Keycloak client secret (null when handover disabled)"
  value       = var.publish_handover_outputs ? azurerm_key_vault_secret.temporal_client_secret[0].name : null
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
  value       = "${local.kv_prefix}-temporal"
}

# =============================================================================
# Dynamic URL Outputs
# =============================================================================

output "domain_name" {
  description = "Base domain name used for URL construction"
  value       = local.resolved_domain_name
  sensitive   = true
}

output "temporal_external_url" {
  description = "External URL for Temporal access (e.g., https://devops03.app-coe.com/temporal)"
  value       = local.temporal_external_url
  sensitive   = true
}

output "temporal_sso_callback_url" {
  description = "SSO callback URL for Keycloak authentication"
  value       = local.temporal_sso_callback_url
  sensitive   = true
}

output "keycloak_realm_url" {
  description = "Keycloak realm URL used for authentication"
  value       = local.keycloak_realm_url
  sensitive   = true
}
