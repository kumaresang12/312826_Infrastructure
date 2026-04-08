# =============================================================================
# S3 + IRSA Sub-Module Outputs
# =============================================================================

output "bucket_name" {
  description = "Evidence API S3 bucket name"
  value       = aws_s3_bucket.evidence.bucket
}

output "bucket_arn" {
  description = "Evidence API S3 bucket ARN"
  value       = aws_s3_bucket.evidence.arn
}

output "bucket_id" {
  description = "Evidence API S3 bucket ID"
  value       = aws_s3_bucket.evidence.id
}

output "irsa_role_arn" {
  description = "IAM Role ARN for IRSA (EKS pod access to S3)"
  value       = aws_iam_role.irsa.arn
}

output "irsa_role_name" {
  description = "IAM Role name for IRSA (EKS pod access to S3)"
  value       = aws_iam_role.irsa.name
}

output "service_account_name" {
  description = "Kubernetes ServiceAccount name for the Evidence API"
  value       = kubernetes_service_account.evidence_api_sa.metadata[0].name
}

output "namespace" {
  description = "Kubernetes namespace for the Evidence API"
  value       = var.secgov_namespace
}
