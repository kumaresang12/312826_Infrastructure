# =============================================================================
# Outputs
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where Dynatrace is deployed"
  value       = try(kubernetes_namespace.dynatrace[0].metadata[0].name, "")
}

output "operator_release_name" {
  description = "Helm release name for the Dynatrace Operator"
  value       = try(helm_release.dynatrace_operator[0].name, "")
}

output "operator_chart_version" {
  description = "Deployed Dynatrace Operator chart version"
  value       = try(helm_release.dynatrace_operator[0].version, "")
}

output "dynakube_name" {
  description = "Name of the DynKube custom resource"
  value       = var.enable_dynatrace ? local.dynakube_name : ""
}

output "eks_cluster_name" {
  description = "EKS cluster name where Dynatrace is deployed"
  value       = local.eks_cluster_name
}
