# =============================================================================
# GitHub OIDC IAM Role Module - Outputs
# =============================================================================
# Outputs for use by workflows and other modules
# =============================================================================

# =============================================================================
# IAM Role Outputs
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

# =============================================================================
# ARN Derivation Outputs
# =============================================================================
# These outputs enable dynamic ARN construction in GitHub Actions workflows
# using the pattern: arn:aws:iam::${account_id}:role/${role_name}

output "aws_account_id" {
  description = "AWS Account ID where the role is created (for ARN derivation)"
  value       = local.aws_account_id
}

output "aws_region" {
  description = "AWS Region where the role is created"
  value       = local.aws_region
}

output "aws_partition" {
  description = "AWS Partition (aws, aws-cn, aws-us-gov) for ARN construction"
  value       = local.aws_partition
}

output "role_arn_pattern" {
  description = "Role ARN pattern: arn:{partition}:iam::{account_id}:role/{role_name}"
  value       = local.role_arn_pattern
}

# =============================================================================
# OIDC Provider Outputs
# =============================================================================

output "oidc_provider_arn" {
  description = "ARN of the GitHub OIDC provider"
  value       = local.oidc_provider_arn
}

output "oidc_provider_url" {
  description = "URL of the GitHub OIDC provider"
  value       = local.github_oidc_url
}

# =============================================================================
# GitHub Actions Configuration Export
# =============================================================================
# Output a complete configuration block that can be used to set up
# GitHub repository secrets and environment variables

output "github_actions_config" {
  description = "Configuration values for GitHub Actions workflow setup"
  value = {
    # Role ARN to use with aws-actions/configure-aws-credentials
    role_arn = aws_iam_role.github_actions.arn
    
    # AWS Account ID for dynamic ARN construction
    aws_account_id = local.aws_account_id
    
    # Role name pattern for deriving ARN: arn:aws:iam::{account_id}:role/{role_name}
    role_name = aws_iam_role.github_actions.name
    
    # AWS Region
    aws_region = local.aws_region
    
    # Maximum session duration
    max_session_duration = var.max_session_duration
    
    # Allowed environments (for documentation)
    allowed_environments = var.allowed_environments
    
    # Allowed branches (for documentation)
    allowed_branches = var.allowed_branches
  }
}
