# =============================================================================
# GitHub OIDC IAM Role Module - Main
# =============================================================================
# Creates an IAM role for GitHub Actions to assume via OIDC federation
# Follows AWS security best practices for GitHub Actions authentication
# =============================================================================

# =============================================================================
# Data Sources
# =============================================================================
# Get current AWS account information for ARN derivation

data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

locals {
  # GitHub OIDC provider URL and thumbprint
  github_oidc_url        = "https://token.actions.githubusercontent.com"
  github_oidc_thumbprint = "ffffffffffffffffffffffffffffffffffffffff"
  
  # =============================================================================
  # AWS Account Information for ARN Derivation
  # =============================================================================
  # Enables dynamic ARN construction using: arn:aws:iam::${account_id}:role/${role_name}
  
  aws_account_id = data.aws_caller_identity.current.account_id
  aws_region     = data.aws_region.current.name
  aws_partition  = data.aws_caller_identity.current.arn != "" ? split(":", data.aws_caller_identity.current.arn)[1] : "aws"
  
  # Role ARN pattern for GitHub Actions to use
  # Format: arn:${partition}:iam::${account_id}:role/${role_name}
  role_arn_pattern = "arn:${local.aws_partition}:iam::${local.aws_account_id}:role/${var.role_name}"
  
  # =============================================================================
  # GitHub OIDC Subject Configuration
  # =============================================================================
  # Build the subject claim conditions based on configuration
  # GitHub OIDC subject format: repo:<org>/<repo>:ref:refs/heads/<branch>
  # or: repo:<org>/<repo>:environment:<environment>
  
  # Base repository subject
  repo_subject = "repo:${var.github_org}/${var.github_repo}"
  
  # Build subject conditions list
  branch_subjects = [
    for branch in var.allowed_branches : "${local.repo_subject}:ref:refs/heads/${branch}"
  ]
  
  environment_subjects = [
    for env in var.allowed_environments : "${local.repo_subject}:environment:${env}"
  ]
  
  # Combine all subject conditions, or use wildcard if none specified
  all_subjects = concat(local.branch_subjects, local.environment_subjects)
  
  # If no specific branches or environments, allow any from this repo
  subject_conditions = length(local.all_subjects) > 0 ? local.all_subjects : ["${local.repo_subject}:*"]
  
  # Determine OIDC provider ARN
  oidc_provider_arn = var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : var.oidc_provider_arn
}

# =============================================================================
# GitHub OIDC Provider
# =============================================================================
# Creates the OIDC provider if it doesn't exist
# Note: Only one GitHub OIDC provider is needed per AWS account

resource "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 1 : 0

  url             = local.github_oidc_url
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [local.github_oidc_thumbprint]

  tags = merge(var.tags, {
    Name        = "github-actions-oidc"
    Description = "GitHub Actions OIDC provider for repository authentication"
  })
}

# =============================================================================
# IAM Role Trust Policy
# =============================================================================
# Defines who can assume the role - in this case, GitHub Actions via OIDC

data "aws_iam_policy_document" "assume_role_policy" {
  statement {
    sid     = "GitHubOIDCAssumeRole"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.subject_conditions
    }
  }
}

# =============================================================================
# IAM Role
# =============================================================================

resource "aws_iam_role" "github_actions" {
  name                 = var.role_name
  assume_role_policy   = data.aws_iam_policy_document.assume_role_policy.json
  max_session_duration = var.max_session_duration

  tags = merge(var.tags, {
    Name        = var.role_name
    Description = "GitHub Actions OIDC role for ${var.github_org}/${var.github_repo}"
  })
}

# =============================================================================
# Managed Policy Attachments
# =============================================================================

resource "aws_iam_role_policy_attachment" "managed_policies" {
  for_each = toset(var.managed_policy_arns)

  role       = aws_iam_role.github_actions.name
  policy_arn = each.value
}

# =============================================================================
# Inline Policies
# =============================================================================

resource "aws_iam_role_policy" "inline_policies" {
  for_each = var.inline_policies

  name   = each.key
  role   = aws_iam_role.github_actions.name
  policy = each.value
}

# =============================================================================
# Terraform State Access Policy
# =============================================================================

data "aws_iam_policy_document" "terraform_state" {
  count = var.enable_terraform_state_access && var.terraform_state_bucket != "" ? 1 : 0

  # S3 bucket access for state storage
  statement {
    sid    = "TerraformStateS3Access"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:ListBucket",
      "s3:GetBucketLocation",
      "s3:GetBucketVersioning"
    ]
    resources = [
      "arn:aws:s3:::${var.terraform_state_bucket}",
      "arn:aws:s3:::${var.terraform_state_bucket}/*"
    ]
  }

  # DynamoDB access for state locking (if configured)
  dynamic "statement" {
    for_each = var.terraform_state_dynamodb_table != "" ? [1] : []
    content {
      sid    = "TerraformStateLocking"
      effect = "Allow"
      actions = [
        "dynamodb:GetItem",
        "dynamodb:PutItem",
        "dynamodb:DeleteItem",
        "dynamodb:DescribeTable"
      ]
      resources = [
        "arn:aws:dynamodb:*:*:table/${var.terraform_state_dynamodb_table}"
      ]
    }
  }
}

resource "aws_iam_role_policy" "terraform_state" {
  count = var.enable_terraform_state_access && var.terraform_state_bucket != "" ? 1 : 0

  name   = "terraform-state-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.terraform_state[0].json
}

# =============================================================================
# EKS Access Policy
# =============================================================================

data "aws_iam_policy_document" "eks_access" {
  count = var.enable_eks_access ? 1 : 0

  # EKS cluster access
  statement {
    sid    = "EKSClusterAccess"
    effect = "Allow"
    actions = [
      "eks:DescribeCluster",
      "eks:ListClusters",
      "eks:DescribeNodegroup",
      "eks:ListNodegroups",
      "eks:DescribeUpdate",
      "eks:ListUpdates",
      "eks:AccessKubernetesApi",
      "eks:UpdateClusterConfig",
      "eks:UpdateNodegroupConfig",
      "eks:TagResource",
      "eks:UntagResource"
    ]
    resources = ["*"]
  }

  # EKS token generation for kubectl access
  statement {
    sid    = "EKSTokenGeneration"
    effect = "Allow"
    actions = [
      "sts:GetCallerIdentity"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "eks_access" {
  count = var.enable_eks_access ? 1 : 0

  name   = "eks-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.eks_access[0].json
}

# =============================================================================
# SSM Parameter Store Access Policy
# =============================================================================

data "aws_iam_policy_document" "ssm_access" {
  count = var.enable_ssm_access ? 1 : 0

  # SSM Parameter Store access
  statement {
    sid    = "SSMParameterAccess"
    effect = "Allow"
    actions = [
      "ssm:GetParameter",
      "ssm:GetParameters",
      "ssm:GetParametersByPath",
      "ssm:PutParameter",
      "ssm:DeleteParameter",
      "ssm:AddTagsToResource",
      "ssm:RemoveTagsFromResource",
      "ssm:ListTagsForResource",
      "ssm:DescribeParameters"
    ]
    resources = var.ssm_parameter_prefix != "" ? [
      "arn:aws:ssm:*:*:parameter${var.ssm_parameter_prefix}",
      "arn:aws:ssm:*:*:parameter${var.ssm_parameter_prefix}/*"
    ] : ["arn:aws:ssm:*:*:parameter/*"]
  }
}

resource "aws_iam_role_policy" "ssm_access" {
  count = var.enable_ssm_access ? 1 : 0

  name   = "ssm-parameter-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.ssm_access[0].json
}

# =============================================================================
# ECR Access Policy
# =============================================================================

data "aws_iam_policy_document" "ecr_access" {
  count = var.enable_ecr_access ? 1 : 0

  statement {
    sid    = "ECRAuth"
    effect = "Allow"
    actions = [
      "ecr:GetAuthorizationToken"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "ECRRepositoryAccess"
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchGetImage",
      "ecr:PutImage",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:DescribeRepositories",
      "ecr:ListImages",
      "ecr:DescribeImages"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "ecr_access" {
  count = var.enable_ecr_access ? 1 : 0

  name   = "ecr-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.ecr_access[0].json
}

# =============================================================================
# S3 Access Policy
# =============================================================================

data "aws_iam_policy_document" "s3_access" {
  count = var.enable_s3_access && length(var.s3_bucket_arns) > 0 ? 1 : 0

  statement {
    sid    = "S3BucketAccess"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:ListBucket",
      "s3:GetBucketLocation"
    ]
    resources = concat(
      var.s3_bucket_arns,
      [for arn in var.s3_bucket_arns : "${arn}/*"]
    )
  }
}

resource "aws_iam_role_policy" "s3_access" {
  count = var.enable_s3_access && length(var.s3_bucket_arns) > 0 ? 1 : 0

  name   = "s3-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.s3_access[0].json
}
