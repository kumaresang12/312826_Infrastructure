# =============================================================================
# Outputs
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where Dynatrace is deployed"
  value       = kubernetes_namespace.dynatrace.metadata[0].name
}

output "operator_release_name" {
  description = "Helm release name for the Dynatrace Operator"
  value       = helm_release.dynatrace_operator.name
}

output "operator_chart_version" {
  description = "Deployed Dynatrace Operator chart version"
  value       = helm_release.dynatrace_operator.version
}

output "dynakube_name" {
  description = "Name of the DynKube custom resource"
  value       = local.dynakube_name
}

output "eks_cluster_name" {
  description = "EKS cluster name where Dynatrace is deployed"
  value       = local.eks_cluster_name
}
