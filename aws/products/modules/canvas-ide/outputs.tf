# =============================================================================
# Outputs for Canvas IDE Submodule
# =============================================================================

output "vscode_uploads_bucket" {
  description = "S3 bucket name for Canvas IDE VSCode extension uploads"
  value       = aws_s3_bucket.vscode_uploads.bucket
}

output "irsa_role_arn" {
  description = "IAM role ARN for Canvas IDE IRSA"
  value       = aws_iam_role.canvas_ide.arn
}

output "ssm_vscode_uploads_bucket_path" {
  description = "SSM parameter path for the VSCode uploads bucket name"
  value       = aws_ssm_parameter.vscode_uploads_bucket.name
}

output "ssm_irsa_role_arn_path" {
  description = "SSM parameter path for the Canvas IDE IRSA role ARN"
  value       = aws_ssm_parameter.irsa_role_arn.name
}
