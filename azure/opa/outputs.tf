# =============================================================================
# OPA Deployment Outputs (Azure)
# =============================================================================

output "opa_namespace" {
  description = "Kubernetes namespace where OPA is deployed"
  value       = kubernetes_namespace.opa.metadata[0].name
}

output "opa_service_account_name" {
  description = "Name of the OPA service account"
  value       = kubernetes_service_account.opa_sa.metadata[0].name
}

output "opa_service_endpoint" {
  description = "OPA internal service endpoint"
  value       = "http://opa.${kubernetes_namespace.opa.metadata[0].name}.svc.cluster.local:8181"
}

# =============================================================================
# Object Storage Outputs (Azure Blob — replaces S3 bucket/ARN/IAM)
# =============================================================================

output "storage_account_name" {
  description = "Storage Account backing the OPA policy bundle"
  value       = local.opa_storage_account_name
}

output "storage_container_name" {
  description = "Blob container holding the OPA policy bundle"
  value       = local.opa_storage_container
}

output "bundle_blob_name" {
  description = "Blob path of the OPA policy bundle"
  value       = local.bundle_blob_name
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
  value       = "${local.kv_prefix}-opa"
}

output "opa_bearer_token_kv_name" {
  description = "Key Vault secret name holding the OPA bearer token (null when handover disabled)"
  value       = var.publish_handover_outputs ? azurerm_key_vault_secret.opa_bearer_token[0].name : null
}

# =============================================================================
# Dynamic URL Outputs
# =============================================================================

output "domain_name" {
  description = "Base domain name used for URL construction"
  value       = local.resolved_domain_name
  sensitive   = true
}

output "opa_external_url" {
  description = "External URL for OPA (published for reference; consumed in-cluster)"
  value       = local.opa_external_url
  sensitive   = true
}
