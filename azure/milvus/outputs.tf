# =============================================================================
# Milvus Deployment Outputs (Azure)
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where Milvus is deployed"
  value       = kubernetes_namespace.milvus.metadata[0].name
}

output "environment_name" {
  description = "Environment name"
  value       = var.environment_name
}

output "environment_type" {
  description = "Environment type (sandbox, development, production)"
  value       = var.environment_type
}

# =============================================================================
# Milvus Service Outputs
# =============================================================================

output "milvus_service_endpoint" {
  description = "Milvus service endpoint for internal cluster access"
  value       = "${var.milvus_release_name}.${kubernetes_namespace.milvus.metadata[0].name}.svc.cluster.local:${var.milvus_service_port}"
}

output "milvus_service_name" {
  description = "Milvus Kubernetes service name"
  value       = var.milvus_release_name
}

output "milvus_service_port" {
  description = "Milvus service port"
  value       = var.milvus_service_port
}

output "helm_release_status" {
  description = "Status of the Milvus Helm release"
  value       = helm_release.milvus.status
}

output "helm_release_version" {
  description = "Version of the Milvus Helm chart deployed"
  value       = helm_release.milvus.version
}

output "milvus_connection_info" {
  description = "Connection information for Milvus clients"
  value = {
    host = "${var.milvus_release_name}.${kubernetes_namespace.milvus.metadata[0].name}.svc.cluster.local"
    port = var.milvus_service_port
    uri  = "http://${var.milvus_release_name}.${kubernetes_namespace.milvus.metadata[0].name}.svc.cluster.local:${var.milvus_service_port}"
  }
}

# =============================================================================
# Object Storage Outputs (Azure Blob — replaces S3 bucket/ARN/IAM)
# =============================================================================

output "storage_account_name" {
  description = "Storage Account backing Milvus object storage"
  value       = local.milvus_storage_account_name
}

output "storage_container_name" {
  description = "Blob container used by Milvus"
  value       = local.milvus_storage_container
}

output "storage_account_id" {
  description = "Resource ID of the Milvus Storage Account (null when using an existing one)"
  value       = var.create_storage_account ? azurerm_storage_account.milvus[0].id : null
}

# =============================================================================
# StorageClass / Node Pool Outputs
# =============================================================================

output "storage_class_name" {
  description = "StorageClass used by Milvus etcd/Pulsar PVCs"
  value       = var.storage_class_name
}

output "dedicated_node_pool_enabled" {
  description = "Whether a dedicated Milvus node pool was created"
  value       = var.enable_dedicated_node_pool
}

output "dedicated_node_pool_name" {
  description = "Name of the dedicated Milvus node pool (null when disabled)"
  value       = var.enable_dedicated_node_pool ? var.node_pool_name : null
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
  value       = "${local.kv_prefix}-milvus"
}

# =============================================================================
# Dynamic URL Outputs
# =============================================================================

output "domain_name" {
  description = "Base domain name used for URL construction"
  value       = local.resolved_domain_name
  sensitive   = true
}

output "milvus_external_url" {
  description = "External URL for Milvus (published for reference; consumed in-cluster)"
  value       = local.milvus_external_url
  sensitive   = true
}
