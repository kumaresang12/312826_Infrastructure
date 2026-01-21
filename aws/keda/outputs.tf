output "keda_namespace" {
  description = "The Kubernetes namespace where KEDA is installed"
  value       = kubernetes_namespace.keda.metadata[0].name
}

output "keda_release_name" {
  description = "The Helm release name for KEDA"
  value       = helm_release.keda.name
}

output "keda_release_status" {
  description = "The status of the KEDA Helm release"
  value       = helm_release.keda.status
}

output "keda_chart_version" {
  description = "The version of the KEDA Helm chart deployed"
  value       = helm_release.keda.version
}

output "eks_cluster_name" {
  description = "The EKS cluster name where KEDA is deployed"
  value       = var.eks_cluster_name
}
