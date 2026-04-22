# =============================================================================
# Dynatrace Submodule Outputs
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where Dynatrace is deployed"
  value       = var.enable_dynatrace ? kubernetes_namespace.dynatrace[0].metadata[0].name : ""
}

output "operator_release_name" {
  description = "Helm release name for the Dynatrace Operator"
  value       = var.enable_dynatrace ? helm_release.dynatrace_operator[0].name : ""
}

output "dynakube_name" {
  description = "Name of the DynKube custom resource"
  value       = var.enable_dynatrace ? helm_release.dynakube[0].name : ""
}
