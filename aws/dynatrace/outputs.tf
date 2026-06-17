# =============================================================================
# Outputs
# =============================================================================

output "dynatrace_namespace" {
  description = "Kubernetes namespace where Dynatrace is deployed"
  value       = var.enable_dynatrace ? kubernetes_namespace.dynatrace[0].metadata[0].name : null
}

output "dynakube_name" {
  description = "Name of the DynKube custom resource"
  value       = var.enable_dynatrace && var.enable_dynakube ? helm_release.dynakube[0].name : null
}

output "s3_log_forwarder_lambda_arn" {
  description = "ARN of the S3 log forwarder Lambda function"
  value       = var.enable_s3_log_forwarder ? module.s3_log_forwarder[0].lambda_function_arn : null
}
