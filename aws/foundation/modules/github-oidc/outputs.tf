# =============================================================================
# GitHub OIDC IAM Role Module - Outputs
# =============================================================================
# Outputs for use by workflows and other modules
# =============================================================================

output "role_arn" {
  description = "ARN of the IAM role for GitHub Actions to assume"
  value       = aws_iam_role.github_actions.arn
}

output "role_name" {
  description = "Name of the IAM role"
  value       = aws_iam_role.github_actions.name
}

output "role_id" {
  description = "ID of the IAM role"
  value       = aws_iam_role.github_actions.id
}

output "oidc_provider_arn" {
  description = "ARN of the GitHub OIDC provider"
  value       = local.oidc_provider_arn
}

output "oidc_provider_url" {
  description = "URL of the GitHub OIDC provider"
  value       = local.github_oidc_url
}
