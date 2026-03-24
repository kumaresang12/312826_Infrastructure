# =============================================================================
# Prisma Cloud Defender Module - Outputs
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where Prisma Defender is deployed"
  value       = var.enable_prisma_defender ? local.namespace : null
}

output "daemonset_name" {
  description = "Name of the Prisma Defender DaemonSet"
  value       = var.enable_prisma_defender ? kubernetes_daemonset.twistlock_defender[0].metadata[0].name : null
}

output "service_name" {
  description = "Name of the Defender admission controller service"
  value       = var.enable_prisma_defender ? kubernetes_service.defender[0].metadata[0].name : null
}

output "service_account_name" {
  description = "Name of the Twistlock service account"
  value       = var.enable_prisma_defender ? kubernetes_service_account.twistlock[0].metadata[0].name : null
}
