output "irsa_role_arn" {
  description = "IAM role ARN for build job pods — also written to SSM at /{env}/riai/agent-builder/irsa/role_arn"
  value       = aws_iam_role.agent_builder.arn
}

output "namespace" {
  description = "Kubernetes namespace where build jobs run — also written to SSM at /{env}/riai/agent-builder/namespace"
  value       = kubernetes_namespace.agent_builds.metadata[0].name
}

output "service_account_name" {
  description = "Kubernetes ServiceAccount name for build job pods — also written to SSM at /{env}/riai/agent-builder/service_account_name"
  value       = kubernetes_service_account.agent_builder.metadata[0].name
}
