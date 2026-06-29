output "build_irsa_role_arn" {
  description = "IAM role ARN for construct-asl build job pods — also at SSM /{env}/riai/construct-asl/build/irsa_role_arn"
  value       = aws_iam_role.build.arn
}

output "build_namespace" {
  description = "Kubernetes namespace where construct-asl build jobs run"
  value       = var.namespace
}

output "build_service_account_name" {
  description = "Kubernetes ServiceAccount name for construct-asl build job pods"
  value       = var.service_account_name
}
