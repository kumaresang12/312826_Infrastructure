# =============================================================================
# Dynatrace Submodule Outputs
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where Dynatrace is deployed"
  value       = kubernetes_namespace.dynatrace.metadata[0].name
}

output "operator_release_name" {
  description = "Helm release name for the Dynatrace Operator"
  value       = helm_release.dynatrace_operator.name
}

output "dynakube_name" {
  description = "Name of the DynKube custom resource"
  value       = var.enable_dynakube ? helm_release.dynakube[0].name : ""
}
