# =============================================================================
# OPA Deployment Outputs
# =============================================================================

output "opa_namespace" {
  description = "Kubernetes namespace where OPA is deployed"
  value       = kubernetes_namespace.opa.metadata[0].name
}

output "opa_service_account_name" {
  description = "Name of the OPA service account"
  value       = kubernetes_service_account.opa_sa.metadata[0].name
}

output "opa_s3_bucket_name" {
  description = "S3 bucket name for OPA bundles"
  value       = aws_s3_bucket.opa_s3_configmap.bucket
}

output "opa_s3_bucket_arn" {
  description = "S3 bucket ARN for OPA bundles"
  value       = aws_s3_bucket.opa_s3_configmap.arn
}

output "opa_iam_role_name" {
  description = "IAM role name for OPA S3 access"
  value       = aws_iam_role.opa_bundle_reader.name
}

output "opa_iam_role_arn" {
  description = "IAM role ARN for OPA S3 access"
  value       = aws_iam_role.opa_bundle_reader.arn
}
