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

# =============================================================================
# Dynamic URL Outputs
# =============================================================================

output "domain_name" {
  description = "Base domain name used for URL construction"
  value       = local.resolved_domain_name
  sensitive   = true
}

output "opa_external_url" {
  description = "External URL for OPA access (e.g., https://devops03.app-coe.com/opa)"
  value       = local.opa_external_url
  sensitive   = true
}

output "sync_opa_policies_s3" {
  description = "Whether to sync OPA policies from the repository to S3 after deployment"
  value       = var.sync_opa_policies_s3
}

output "opa_bearer_token_ssm_path" {
  description = "SSM Parameter Store path for the OPA bearer token (SecureString)"
  value       = aws_ssm_parameter.opa_bearer_token.name
}
