# =============================================================================
# Namespace Outputs
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where OpenViking is deployed"
  value       = kubernetes_namespace.openviking.metadata[0].name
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
# EKS Cluster (from SSM)
# =============================================================================

output "eks_cluster_name" {
  description = "EKS cluster name (resolved from SSM)"
  value       = local.eks_cluster_name
  sensitive   = true
}

# =============================================================================
# OpenViking Service Outputs
# =============================================================================

output "openviking_service_endpoint" {
  description = "OpenViking service endpoint for internal cluster access"
  value       = "${var.openviking_release_name}.${kubernetes_namespace.openviking.metadata[0].name}.svc.cluster.local:${var.openviking_service_port}"
}

output "openviking_service_name" {
  description = "OpenViking Kubernetes service name"
  value       = var.openviking_release_name
}

output "openviking_service_port" {
  description = "OpenViking service port"
  value       = var.openviking_service_port
}

output "helm_release_status" {
  description = "Status of the OpenViking Helm release"
  value       = helm_release.openviking.status
}

output "openviking_version" {
  description = "OpenViking version deployed"
  value       = var.openviking_version
}

# =============================================================================
# Storage Class Outputs
# =============================================================================

output "storage_class_name" {
  description = "Name of the storage class used for OpenViking persistence"
  value       = var.persistence_storage_class != "" ? var.persistence_storage_class : var.storage_class_name
}

# =============================================================================
# Connection Information
# =============================================================================

output "openviking_connection_info" {
  description = "Connection information for OpenViking clients"
  value = {
    host = "${var.openviking_release_name}.${kubernetes_namespace.openviking.metadata[0].name}.svc.cluster.local"
    port = var.openviking_service_port
    uri  = "http://${var.openviking_release_name}.${kubernetes_namespace.openviking.metadata[0].name}.svc.cluster.local:${var.openviking_service_port}"
  }
}

# =============================================================================
# Dynamic URL Outputs
# =============================================================================

output "domain_name" {
  description = "Base domain name used for URL construction"
  value       = local.resolved_domain_name
}

output "openviking_external_url" {
  description = "External URL for OpenViking access (e.g., https://devops03.app-coe.com/openviking)"
  value       = local.openviking_external_url
}
