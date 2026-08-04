# =============================================================================
# IAM Bootstrap Module - Outputs
# =============================================================================
# Outputs for configuring GitHub Actions and downstream infrastructure.
# These values are used to set up GitHub repository environment variables.
# =============================================================================

# =============================================================================
# IAM Role Information
# =============================================================================

output "role_arn" {
  description = "ARN of the IAM role for GitHub Actions"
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
# AWS Account Information (for ARN Derivation)
# =============================================================================

output "aws_account_id" {
  description = "AWS Account ID - use this in GitHub environment variables"
  value       = local.aws_account_id
}

output "aws_region" {
  description = "AWS Region where resources are created"
  value       = local.aws_region
}

output "aws_partition" {
  description = "AWS Partition (aws, aws-cn, aws-us-gov)"
  value       = local.aws_partition
}

# =============================================================================
# OIDC Provider Information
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
# GitHub Actions Configuration
# =============================================================================

output "github_actions_config" {
  description = "Complete configuration for GitHub Actions - copy these values to your repository settings"
  value = {
    # Required GitHub environment variables
    aws_account_id = local.aws_account_id
    aws_region     = local.aws_region
    role_arn       = aws_iam_role.github_actions.arn
    role_name      = aws_iam_role.github_actions.name
    
    # OIDC provider info
    oidc_provider_arn = local.oidc_provider_arn
    
    # Trust policy configuration
    account_type         = var.account_type
    github_org           = var.github_org
    repo_pattern         = var.repo_pattern
    allowed_environments = local.allowed_environments
  }
}

# =============================================================================
# ARN Derivation Pattern
# =============================================================================

output "role_arn_pattern" {
  description = "Pattern for deriving role ARN: arn:aws:iam::{account_id}:role/{role_name}"
  value       = "arn:${local.aws_partition}:iam::${local.aws_account_id}:role/${var.role_name}"
}

output "role_arn_derivation_example" {
  description = "Example of how to derive the role ARN in GitHub Actions"
  value       = "arn:aws:iam::$${AWS_ACCOUNT_ID}:role/${var.role_name}"
}

# =============================================================================
# Enabled Policies Summary
# =============================================================================

output "enabled_policies" {
  description = "Summary of enabled IAM policies"
  value = {
    terraform_state_access     = var.enable_terraform_state_access
    eks_access                 = var.enable_eks_access
    ssm_access                 = var.enable_ssm_access
    ecr_access                 = var.enable_ecr_access
    s3_access                  = var.enable_s3_access
    iam_access                 = var.enable_iam_access
    vpc_access                 = var.enable_vpc_access
    rds_access                 = var.enable_rds_access
    neptune_graph_access       = var.enable_neptune_graph_access
    efs_access                 = var.enable_efs_access
    secrets_manager_access     = var.enable_secrets_manager_access
    kms_access                 = var.enable_kms_access
    cloudwatch_logs_access     = var.enable_cloudwatch_logs_access
    route53_access             = var.enable_route53_access
    acm_access                 = var.enable_acm_access
    elb_access                 = var.enable_elb_access
    autoscaling_access         = var.enable_autoscaling_access
    ec2_launch_template_access = var.enable_ec2_launch_template_access
  }
}

# =============================================================================
# Next Steps Output
# =============================================================================

output "next_steps" {
  description = "Instructions for completing the setup"
  value       = <<-EOT
    
    ============================================================================
    IAM Bootstrap Complete!
    ============================================================================
    
    Account Type: ${var.account_type}
    Role ARN: ${aws_iam_role.github_actions.arn}
    
    Allowed Environments: ${join(", ", local.allowed_environments)}
    
    Repository Pattern: ${var.repo_pattern}
    
    NEXT STEPS:
    
    1. Configure GitHub Environment branch restrictions:
       
       Settings → Environments → [env] → Deployment branches
       
       Recommended branch patterns per account type:
       - production:  main, hotfix/*
       - staging:     main, release/*, hotfix/*
       - engineering: main, release/*, dev, feat/*, bugfix/*
       - sandbox:     All branches
    
    2. Configure GitHub Repository Environment Variables:
       
       For EACH environment available, set:
       
       AWS_ACCOUNT_ID = ${local.aws_account_id}
       AWS_REGION     = ${local.aws_region}
    
    2. The aws-oidc-auth action will derive the role ARN automatically:
       
       arn:aws:iam::${local.aws_account_id}:role/github-actions-deploy
    
    3. You can now run infrastructure deployments using OIDC authentication!
    
    ============================================================================
  EOT
}
