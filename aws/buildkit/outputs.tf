output "buildkit_irsa_role_arn" {
  description = "IAM role ARN for BuildKit job pods — also written to SSM at /{env}/riai/buildkit/irsa/role_arn"
  value       = aws_iam_role.buildkit.arn
}

output "buildkit_namespace" {
  description = "Kubernetes namespace where BuildKit jobs run"
  value       = kubernetes_namespace.agent_builds.metadata[0].name
}

output "buildkit_service_account" {
  description = "Kubernetes ServiceAccount name for BuildKit job pods"
  value       = kubernetes_service_account.buildkit.metadata[0].name
}
