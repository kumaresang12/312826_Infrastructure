# =============================================================================
# IAM Bootstrap Module - Main
# =============================================================================
# Standalone module to create GitHub Actions OIDC authentication infrastructure.
# This module MUST be deployed BEFORE any other infrastructure that uses OIDC.
#
# IMPORTANT: This module is ACCOUNT-SPECIFIC, not environment-specific.
# A single IAM role is created per AWS account based on the account_type.
# Branch restrictions are enforced via GitHub Environment protection rules:
#   Settings → Environments → [env] → Deployment branches
#
# Bootstrap Process:
# 1. Run this module manually with AWS CLI credentials (one-time setup)
# 2. All subsequent infrastructure deployments use OIDC authentication
# =============================================================================

# =============================================================================
# Data Sources
# =============================================================================

data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

locals {
  # GitHub OIDC provider URL and thumbprint
  github_oidc_url        = "https://token.actions.githubusercontent.com"
  github_oidc_thumbprint = "ffffffffffffffffffffffffffffffffffffffff"

  # AWS Account Information for ARN Derivation
  aws_account_id = data.aws_caller_identity.current.account_id
  aws_region     = data.aws_region.current.name
  aws_partition  = data.aws_caller_identity.current.arn != "" ? split(":", data.aws_caller_identity.current.arn)[1] : "aws"

  # Role ARN pattern for GitHub Actions
  # Format: arn:${partition}:iam::${account_id}:role/${role_name}
  role_arn = "arn:${local.aws_partition}:iam::${local.aws_account_id}:role/${var.role_name}"

  # =============================================================================
  # Environment Mapping by Account Type
  # =============================================================================
  # Environments hosted in each account type. Branch restrictions are enforced
  # via GitHub Environment protection rules, not IAM trust policy.

  environment_patterns = {
    production  = ["prod01", "pinkfish-approval"]
    staging     = ["uat01", "demo01", "demo02", "demo03", "perf01", "sec01", "train", "umpdemo", "uat02", "perf02", "demo04", "pinkfish-approval"]
    engineering = ["dev01", "dev02", "test01", "umpdev*", "test02", "pinkfish-approval"]    
    sandbox     = ["devops*", "umpsbx*", "sbeng*", "taksbx01", "tltsbx01", "rtrsbx01", "pinkfish-approval"]
    adobe       = ["adobe", "pinkfish-approval"]
    adgp        = ["adgp", "pinkfish-approval"]
    sap         = ["sap", "pinkfish-approval"]
    oracle      = ["oracle", "pinkfish-approval"]
    pega        = ["pega", "pinkfish-approval"]
    myisp       = ["myisp", "pinkfish-approval"]
    banking     = ["banking", "pinkfish-approval"]
  }

  # Get environment patterns for the current account type
  allowed_environments = local.environment_patterns[var.account_type]

  # =============================================================================
  # GitHub OIDC Subject Configuration
  # =============================================================================
  # Build trust policy subjects using environment-based conditions.
  # Branch restrictions are enforced via GitHub Environment protection rules.
  #
  # IMPORTANT: Configure branch restrictions in GitHub repository settings:
  #   Settings → Environments → [env] → Deployment branches
  # This ensures only allowed branches can deploy to each environment.

  # Repository pattern for trust policy (e.g., "312826_*" matches all 312826_ repos)
  repo_pattern = "repo:${var.github_org}/${var.repo_pattern}"

  # Build subject conditions using environment-based subjects only
  # Branch restrictions are enforced via GitHub Environment protection rules
  repo_subjects = concat(
    # Environment-based subjects (for deployment workflows)
    [
      for env in local.allowed_environments :
      "${local.repo_pattern}:environment:${env}"
    ],
    # Tag-based subjects (for releases)
    ["${local.repo_pattern}:ref:refs/tags/v*"],
    # Build-only subjects (for CI/build workflows without environment binding)
    # These allow specific repos to run on allowed branches without an environment
    flatten([
      for repo in var.build_only_repos : [
        for branch in var.build_only_branches :
        "repo:${var.github_org}/${repo}:ref:refs/heads/${branch}"
      ]
    ])
  )

  # Final subject conditions for the trust policy
  subject_conditions = local.repo_subjects

  # Common tags
  common_tags = merge(var.tags, {
    Module      = "iam-bootstrap"
    ManagedBy   = "OpenTofu"
    Purpose     = "GitHub Actions OIDC Authentication"
    AccountId   = local.aws_account_id
    AccountType = var.account_type
    GitHubOrg   = var.github_org
    GitHubRepo  = "312826_Infrastructure"
  })
}

# =============================================================================
# GitHub OIDC Provider
# =============================================================================
# Creates the OIDC identity provider for GitHub Actions.
# Only ONE provider is needed per AWS account (shared across all roles).

resource "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 1 : 0

  url             = local.github_oidc_url
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [local.github_oidc_thumbprint]

  tags = merge(local.common_tags, {
    Name        = "github-actions-oidc"
    Description = "GitHub Actions OIDC provider for ${var.github_org}"
  })
}

# Reference existing OIDC provider if not creating
data "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 0 : 1
  url   = local.github_oidc_url
}

locals {
  oidc_provider_arn = var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn
}

# =============================================================================
# IAM Role Trust Policy
# =============================================================================
# Defines who can assume the role - GitHub Actions via OIDC federation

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
# Account-level role for GitHub Actions deployments

resource "aws_iam_role" "github_actions" {
  name                 = var.role_name
  assume_role_policy   = data.aws_iam_policy_document.assume_role_policy.json
  max_session_duration = var.max_session_duration

  tags = merge(local.common_tags, {
    Name        = var.role_name
    Description = "GitHub Actions OIDC role for ${var.github_org}"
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
# Inline Policies (Custom)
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
# Required for Terraform/OpenTofu to manage remote state

data "aws_iam_policy_document" "terraform_state" {
  count = var.enable_terraform_state_access && length(var.terraform_state_buckets) > 0 ? 1 : 0

  # S3 bucket access for state storage
  statement {
    sid    = "TerraformStateS3List"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
      "s3:GetBucketLocation",
      "s3:GetBucketVersioning"
    ]
    resources = [
      for bucket in var.terraform_state_buckets : "arn:aws:s3:::${bucket}"
    ]
  }

  statement {
    sid    = "TerraformStateS3Objects"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject"
    ]
    resources = [
      for bucket in var.terraform_state_buckets : "arn:aws:s3:::${bucket}/*"
    ]
  }

  # DynamoDB access for state locking
  dynamic "statement" {
    for_each = length(var.terraform_state_dynamodb_tables) > 0 ? [1] : []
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
        for table in var.terraform_state_dynamodb_tables : "arn:aws:dynamodb:*:${local.aws_account_id}:table/${table}"
      ]
    }
  }
}

resource "aws_iam_role_policy" "terraform_state" {
  count = var.enable_terraform_state_access && length(var.terraform_state_buckets) > 0 ? 1 : 0

  name   = "terraform-state-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.terraform_state[0].json
}

# =============================================================================
# EKS + ECS Access Policy (Container Orchestration)
# =============================================================================
# Combined into a single managed policy to conserve the managed-policy quota
# (default 10 per role). EKS for cluster + kubectl access; ECS for cluster,
# service, task-definition, and task management (used by the codegen-apps
# pipeline in the Canvas submodule).
#
# Note on ECS scoping: ecs:RegisterTaskDefinition and ecs:DescribeTaskDefinition
# cannot be scoped to a specific resource ARN (AWS limitation). We leave
# Resource = "*" and rely on the trust policy + account boundary for isolation.

data "aws_iam_policy_document" "eks_access" {
  count = var.enable_eks_access ? 1 : 0

  # EKS cluster management
  statement {
    sid    = "EKSClusterManagement"
    effect = "Allow"
    actions = [
      "eks:CreateCluster",
      "eks:DeleteCluster",
      "eks:UpdateClusterVersion",
      "eks:DescribeCluster",
      "eks:ListClusters",
      "eks:DescribeNodegroup",
      "eks:ListNodegroups",
      "eks:DescribeUpdate",
      "eks:ListUpdates",
      "eks:AccessKubernetesApi",
      "eks:UpdateClusterConfig",
      "eks:UpdateNodegroupConfig",
      "eks:CreateNodegroup",
      "eks:DeleteNodegroup",
      "eks:TagResource",
      "eks:UntagResource",
      "eks:DescribeAddon",
      "eks:ListAddons",
      "eks:CreateAddon",
      "eks:UpdateAddon",
      "eks:DeleteAddon",
      "eks:DescribeAddonVersions",
      "eks:DescribeAccessEntry",
      "eks:ListAccessEntries",
      "eks:CreateAccessEntry",
      "eks:DeleteAccessEntry",
      "eks:UpdateAccessEntry",
      "eks:AssociateAccessPolicy",
      "eks:DisassociateAccessPolicy",
      "eks:ListAssociatedAccessPolicies",
      "eks:CreateFargateProfile",
      "eks:DeleteFargateProfile",
      "eks:DescribeFargateProfile",
      "eks:ListFargateProfiles"
    ]
    resources = ["*"]
  }

  # STS for kubectl authentication
  statement {
    sid    = "STSGetCallerIdentity"
    effect = "Allow"
    actions = [
      "sts:GetCallerIdentity"
    ]
    resources = ["*"]
  }

  # ECS cluster management (for the canvas codegen-apps cluster)
  statement {
    sid    = "ECSClusterManagement"
    effect = "Allow"
    actions = [
      "ecs:CreateCluster",
      "ecs:DeleteCluster",
      "ecs:DescribeClusters",
      "ecs:ListClusters",
      "ecs:UpdateCluster",
      "ecs:PutClusterCapacityProviders",
      "ecs:TagResource",
      "ecs:UntagResource",
      "ecs:ListTagsForResource",
    ]
    resources = ["*"]
  }

  # ECS task definitions (per codegen-app)
  statement {
    sid    = "ECSTaskDefinitionManagement"
    effect = "Allow"
    actions = [
      "ecs:RegisterTaskDefinition",
      "ecs:DescribeTaskDefinition",
      "ecs:DeregisterTaskDefinition",
      "ecs:ListTaskDefinitions",
      "ecs:ListTaskDefinitionFamilies",
    ]
    resources = ["*"]
  }

  # ECS services (per codegen-app)
  statement {
    sid    = "ECSServiceManagement"
    effect = "Allow"
    actions = [
      "ecs:CreateService",
      "ecs:UpdateService",
      "ecs:DescribeServices",
      "ecs:ListServices",
      "ecs:DeleteService",
      "ecs:UpdateServicePrimaryTaskSet",
      "ecs:DescribeTaskSets",
      "ecs:CreateTaskSet",
      "ecs:UpdateTaskSet",
      "ecs:DeleteTaskSet",
    ]
    resources = ["*"]
  }

  # ECS task operations (run/stop/describe for ops + ad-hoc tasks)
  statement {
    sid    = "ECSTaskOperations"
    effect = "Allow"
    actions = [
      "ecs:RunTask",
      "ecs:StopTask",
      "ecs:DescribeTasks",
      "ecs:ListTasks",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "eks_access" {
  count = var.enable_eks_access ? 1 : 0

  name        = "${var.role_name}-eks-access"
  description = "EKS and ECS cluster/service management; kubectl auth via STS"
  policy      = data.aws_iam_policy_document.eks_access[0].json

  tags = merge(local.common_tags, {
    Name = "${var.role_name}-eks-access"
  })
}

resource "aws_iam_role_policy_attachment" "eks_access" {
  count = var.enable_eks_access ? 1 : 0

  role       = aws_iam_role.github_actions.name
  policy_arn = aws_iam_policy.eks_access[0].arn
}

# =============================================================================
# SSM Parameter Store Access Policy
# =============================================================================
# Required for reading/writing configuration parameters

data "aws_iam_policy_document" "ssm_access" {
  count = var.enable_ssm_access ? 1 : 0

  # DescribeParameters requires * resource (it's a global list operation)
  statement {
    sid    = "SSMDescribeParameters"
    effect = "Allow"
    actions = [
      "ssm:DescribeParameters"
    ]
    resources = ["*"]
  }

  # Parameter-specific operations can be scoped to paths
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
      "ssm:ListTagsForResource"
    ]
    # Allow access to all environment prefixes
    resources = length(var.ssm_parameter_prefixes) > 0 ? flatten([
      for prefix in var.ssm_parameter_prefixes : [
        "arn:aws:ssm:*:${local.aws_account_id}:parameter${prefix}",
        "arn:aws:ssm:*:${local.aws_account_id}:parameter${prefix}/*"
      ]
    ]) : ["arn:aws:ssm:*:${local.aws_account_id}:parameter/*"]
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
# Required for container image operations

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
      "ecr:CreateRepository",
      "ecr:PutLifecyclePolicy",
      "ecr:ListImages",
      "ecr:DescribeImages",
      "ecr:TagResource",
      "ecr:ListTagsForResource",
      "ecr:DeleteRepository",
      "ecr:GetLifecyclePolicy",
      "ecr:PutLifecyclePolicy",
      "ecr:DeleteLifecyclePolicy",
      "ecr:StartImageScan",
      "ecr:DescribeImageScanFindings",
      "ecr:GetRepositoryPolicy",
      "ecr:SetRepositoryPolicy",
      "ecr:DeleteRepositoryPolicy"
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
# Required for artifact storage and backup operations

data "aws_iam_policy_document" "s3_access" {
  count = var.enable_s3_access ? 1 : 0

  statement {
    sid    = "S3BucketAccess"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetObjectTagging",
      "s3:GetObjectVersion",
      "s3:PutObject",
      "s3:PutObjectTagging",
      "s3:DeleteObject",
      "s3:DeleteObjectVersion",
      "s3:DeleteObjectTagging",
      "s3:ListBucket",
      "s3:ListBucketVersions",
      "s3:GetBucketLocation",
      "s3:GetBucketVersioning",
      "s3:GetBucketPublicAccessBlock",
      "s3:GetBucketPolicy",
      "s3:GetBucketAcl",
      "s3:GetBucketCors",
      "s3:GetBucketWebsite",
      "s3:GetBucketLogging",
      "s3:GetBucketRequestPayment",
      "s3:GetBucketTagging",
      "s3:GetEncryptionConfiguration",
      "s3:GetLifecycleConfiguration",
      "s3:GetReplicationConfiguration",
      "s3:GetAccelerateConfiguration",
      "s3:GetBucketObjectLockConfiguration",
      "s3:CreateBucket",
      "s3:DeleteBucket",
      "s3:PutBucketVersioning",
      "s3:PutBucketPublicAccessBlock",
      "s3:PutBucketPolicy",
      "s3:DeleteBucketPolicy",
      "s3:PutBucketAcl",
      "s3:PutBucketCors",
      "s3:DeleteBucketCors",
      "s3:PutBucketWebsite",
      "s3:DeleteBucketWebsite",
      "s3:PutBucketLogging",
      "s3:PutBucketRequestPayment",
      "s3:PutBucketTagging",
      "s3:PutEncryptionConfiguration",
      "s3:PutLifecycleConfiguration",
      "s3:PutReplicationConfiguration",
      "s3:DeleteBucketTagging",
      "s3:GetBucketNotification",
      "s3:PutBucketNotification"
    ]
    resources = length(var.s3_bucket_arns) > 0 ? concat(
      var.s3_bucket_arns,
      [for arn in var.s3_bucket_arns : "${arn}/*"]
    ) : ["*"]
  }

  statement {
    sid    = "S3ListBuckets"
    effect = "Allow"
    actions = [
      "s3:ListAllMyBuckets"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "s3_access" {
  count = var.enable_s3_access ? 1 : 0

  name   = "s3-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.s3_access[0].json
}

# =============================================================================
# IAM Access Policy
# =============================================================================
# Required for creating IAM roles for EKS service accounts (IRSA)
# Created as Managed Policy (not inline) to avoid inline policy size limits

data "aws_iam_policy_document" "iam_access" {
  count = var.enable_iam_access ? 1 : 0

  statement {
    sid    = "IAMRoleManagement"
    effect = "Allow"
    actions = [
      "iam:CreateRole",
      "iam:DeleteRole",
      "iam:GetRole",
      "iam:UpdateRole",
      "iam:TagRole",
      "iam:UntagRole",
      "iam:ListRoleTags",
      "iam:AttachRolePolicy",
      "iam:DetachRolePolicy",
      "iam:PutRolePolicy",
      "iam:DeleteRolePolicy",
      "iam:GetRolePolicy",
      "iam:ListRolePolicies",
      "iam:UpdateAssumeRolePolicy",
      "iam:ListInstanceProfilesForRole",
      "iam:ListAttachedRolePolicies"
    ]
    resources = [
      "arn:aws:iam::${local.aws_account_id}:role/*"
    ]
  }

  statement {
    sid    = "IAMPolicyManagement"
    effect = "Allow"
    actions = [
      "iam:CreatePolicy",
      "iam:DeletePolicy",
      "iam:GetPolicy",
      "iam:GetPolicyVersion",
      "iam:ListPolicyVersions",
      "iam:CreatePolicyVersion",
      "iam:DeletePolicyVersion",
      "iam:TagPolicy",
      "iam:UntagPolicy"
    ]
    resources = [
      "arn:aws:iam::${local.aws_account_id}:policy/*"
    ]
  }

  statement {
    sid    = "IAMOpenIDConnectProvider"
    effect = "Allow"
    actions = [
      "iam:CreateOpenIDConnectProvider",
      "iam:DeleteOpenIDConnectProvider",
      "iam:UpdateOpenIDConnectProviderThumbprint",
      "iam:AddClientIDToOpenIDConnectProvider",
      "iam:RemoveClientIDFromOpenIDConnectProvider",
      "iam:GetOpenIDConnectProvider",
      "iam:ListOpenIDConnectProviders",
      "iam:TagOpenIDConnectProvider",
      "iam:UntagOpenIDConnectProvider"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "IAMInstanceProfiles"
    effect = "Allow"
    actions = [
      "iam:CreateInstanceProfile",
      "iam:DeleteInstanceProfile",
      "iam:GetInstanceProfile",
      "iam:AddRoleToInstanceProfile",
      "iam:RemoveRoleFromInstanceProfile",
      "iam:TagInstanceProfile",
      "iam:UntagInstanceProfile"
    ]
    resources = [
      "arn:aws:iam::${local.aws_account_id}:instance-profile/*"
    ]
  }

  statement {
    sid    = "IAMPassRole"
    effect = "Allow"
    actions = [
      "iam:PassRole"
    ]
    resources = [
      "arn:aws:iam::${local.aws_account_id}:role/*"
    ]
  }

  # Service-Linked Role creation (merged here to reduce managed policy count).
  # NOTE: This statement requires enable_iam_access = true. Since IRSA (and all
  # services) depend on IAM access, this is always enabled in practice.
  statement {
    sid    = "ServiceLinkedRoleCreation"
    effect = "Allow"
    actions = [
      "iam:CreateServiceLinkedRole"
    ]
    resources = ["*"]
    condition {
      test     = "StringLike"
      variable = "iam:AWSServiceName"
      values = [
        "rds.amazonaws.com",
        "elasticloadbalancing.amazonaws.com",
        "autoscaling.amazonaws.com",
        "application-autoscaling.amazonaws.com",
        "eks.amazonaws.com",
        "eks-nodegroup.amazonaws.com",
        "eks-fargate.amazonaws.com",
        "elasticfilesystem.amazonaws.com",
        "wafv2.amazonaws.com",
      ]
    }
  }
}

resource "aws_iam_policy" "iam_access" {
  count = var.enable_iam_access ? 1 : 0

  name        = "${var.role_name}-iam-access"
  description = "IAM role and policy management for EKS service accounts (IRSA)"
  policy      = data.aws_iam_policy_document.iam_access[0].json

  tags = merge(local.common_tags, {
    Name = "${var.role_name}-iam-access"
  })
}

resource "aws_iam_role_policy_attachment" "iam_access" {
  count = var.enable_iam_access ? 1 : 0

  role       = aws_iam_role.github_actions.name
  policy_arn = aws_iam_policy.iam_access[0].arn
}

# =============================================================================
# VPC and Network Access Policy
# =============================================================================
# Required for network resource management
# Created as Managed Policy (not inline) to avoid inline policy size limits

data "aws_iam_policy_document" "vpc_access" {
  count = var.enable_vpc_access ? 1 : 0

  statement {
    sid    = "VPCReadAccess"
    effect = "Allow"
    actions = [
      "ec2:DescribeVpcs",
      "ec2:DescribeSubnets",
      "ec2:DescribeSecurityGroups",
      "ec2:DescribeSecurityGroupRules",
      "ec2:DescribeRouteTables",
      "ec2:DescribeNetworkAcls",
      "ec2:DescribeInternetGateways",
      "ec2:DescribeNatGateways",
      "ec2:DescribeVpcEndpoints",
      "ec2:DescribeAddresses",
      "ec2:DescribeAddressesAttribute",
      "ec2:DescribeAvailabilityZones",
      "ec2:DescribeTags",
      "ec2:DescribeNetworkInterfaces",
      "ec2:DescribeNetworkInterfaceAttribute",
      "ec2:DescribeVpcAttribute",
      "ec2:DescribePrefixLists",
      "ec2:DescribeAccountAttributes"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "SecurityGroupManagement"
    effect = "Allow"
    actions = [
      "ec2:CreateSecurityGroup",
      "ec2:DeleteSecurityGroup",
      "ec2:AuthorizeSecurityGroupIngress",
      "ec2:AuthorizeSecurityGroupEgress",
      "ec2:RevokeSecurityGroupIngress",
      "ec2:RevokeSecurityGroupEgress",
      "ec2:ModifySecurityGroupRules",
      "ec2:CreateTags",
      "ec2:DeleteTags"
    ]
    resources = ["*"]
  }

  # Network interface management (required for EFS mount targets)
  statement {
    sid    = "NetworkInterfaceManagement"
    effect = "Allow"
    actions = [
      "ec2:CreateNetworkInterface",
      "ec2:DeleteNetworkInterface",
      "ec2:ModifyNetworkInterfaceAttribute"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "vpc_access" {
  count = var.enable_vpc_access ? 1 : 0

  name        = "${var.role_name}-vpc-access"
  description = "VPC and network resource management permissions"
  policy      = data.aws_iam_policy_document.vpc_access[0].json

  tags = merge(local.common_tags, {
    Name = "${var.role_name}-vpc-access"
  })
}

resource "aws_iam_role_policy_attachment" "vpc_access" {
  count = var.enable_vpc_access ? 1 : 0

  role       = aws_iam_role.github_actions.name
  policy_arn = aws_iam_policy.vpc_access[0].arn
}

# =============================================================================
# RDS/Aurora Access Policy
# =============================================================================
# Required for database management
# Created as Managed Policy (not inline) to avoid inline policy size limits

data "aws_iam_policy_document" "rds_access" {
  count = var.enable_rds_access ? 1 : 0

  statement {
    sid    = "RDSClusterManagement"
    effect = "Allow"
    actions = [
      "rds:DescribeDBClusters",
      "rds:DescribeDBInstances",
      "rds:DescribeDBSubnetGroups",
      "rds:DescribeDBParameterGroups",
      "rds:DescribeDBClusterParameterGroups",
      "rds:DescribeDBParameters",
      "rds:DescribeDBClusterParameters",
      "rds:DescribeGlobalClusters",
      "rds:CreateDBCluster",
      "rds:DeleteDBCluster",
      "rds:ModifyDBCluster",
      "rds:CreateDBInstance",
      "rds:DeleteDBInstance",
      "rds:ModifyDBInstance",
      "rds:CreateDBSubnetGroup",
      "rds:DeleteDBSubnetGroup",
      "rds:ModifyDBSubnetGroup",
      "rds:CreateDBClusterParameterGroup",
      "rds:DeleteDBClusterParameterGroup",
      "rds:ModifyDBClusterParameterGroup",
      "rds:CreateDBParameterGroup",
      "rds:DeleteDBParameterGroup",
      "rds:ModifyDBParameterGroup",
      "rds:AddTagsToResource",
      "rds:RemoveTagsFromResource",
      "rds:ListTagsForResource"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "rds_access" {
  count = var.enable_rds_access ? 1 : 0

  name        = "${var.role_name}-rds-access"
  description = "RDS/Aurora database management permissions"
  policy      = data.aws_iam_policy_document.rds_access[0].json

  tags = merge(local.common_tags, {
    Name = "${var.role_name}-rds-access"
  })
}

resource "aws_iam_role_policy_attachment" "rds_access" {
  count = var.enable_rds_access ? 1 : 0

  role       = aws_iam_role.github_actions.name
  policy_arn = aws_iam_policy.rds_access[0].arn
}

# =============================================================================
# EFS Access Policy
# =============================================================================
# Required for EFS file system management

data "aws_iam_policy_document" "efs_access" {
  count = var.enable_efs_access ? 1 : 0

  statement {
    sid    = "EFSManagement"
    effect = "Allow"
    actions = [
      "elasticfilesystem:CreateFileSystem",
      "elasticfilesystem:DeleteFileSystem",
      "elasticfilesystem:DescribeFileSystems",
      "elasticfilesystem:CreateMountTarget",
      "elasticfilesystem:DeleteMountTarget",
      "elasticfilesystem:DescribeMountTargets",
      "elasticfilesystem:DescribeMountTargetSecurityGroups",
      "elasticfilesystem:ModifyMountTargetSecurityGroups",
      "elasticfilesystem:CreateAccessPoint",
      "elasticfilesystem:DeleteAccessPoint",
      "elasticfilesystem:DescribeAccessPoints",
      "elasticfilesystem:TagResource",
      "elasticfilesystem:UntagResource",
      "elasticfilesystem:ListTagsForResource",
      "elasticfilesystem:PutBackupPolicy",
      "elasticfilesystem:DescribeBackupPolicy",
      "elasticfilesystem:PutLifecycleConfiguration",
      "elasticfilesystem:DescribeLifecycleConfiguration",
      "elasticfilesystem:PutFileSystemPolicy",
      "elasticfilesystem:DeleteFileSystemPolicy",
      "elasticfilesystem:DescribeFileSystemPolicy"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "efs_access" {
  count = var.enable_efs_access ? 1 : 0

  name   = "efs-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.efs_access[0].json
}

# =============================================================================
# Secrets Manager Access Policy
# =============================================================================
# Required for secrets management

data "aws_iam_policy_document" "secrets_manager_access" {
  count = var.enable_secrets_manager_access ? 1 : 0

  statement {
    sid    = "SecretsManagerAccess"
    effect = "Allow"
    actions = [
      "secretsmanager:GetSecretValue",
      "secretsmanager:DescribeSecret",
      "secretsmanager:CreateSecret",
      "secretsmanager:UpdateSecret",
      "secretsmanager:DeleteSecret",
      "secretsmanager:TagResource",
      "secretsmanager:UntagResource",
      "secretsmanager:PutSecretValue",
      "secretsmanager:GetRandomPassword"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "secrets_manager_access" {
  count = var.enable_secrets_manager_access ? 1 : 0

  name   = "secrets-manager-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.secrets_manager_access[0].json
}

# =============================================================================
# KMS Access Policy
# =============================================================================
# Required for encryption key management

data "aws_iam_policy_document" "kms_access" {
  count = var.enable_kms_access ? 1 : 0

  statement {
    sid    = "KMSKeyManagement"
    effect = "Allow"
    actions = [
      "kms:CreateKey",
      "kms:DescribeKey",
      "kms:GetKeyPolicy",
      "kms:GetKeyRotationStatus",
      "kms:ListResourceTags",
      "kms:PutKeyPolicy",
      "kms:TagResource",
      "kms:UntagResource",
      "kms:EnableKeyRotation",
      "kms:DisableKeyRotation",
      "kms:ScheduleKeyDeletion",
      "kms:CreateAlias",
      "kms:DeleteAlias",
      "kms:UpdateAlias",
      "kms:ListAliases"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "KMSEncryptDecrypt"
    effect = "Allow"
    actions = [
      "kms:Encrypt",
      "kms:Decrypt",
      "kms:GenerateDataKey",
      "kms:GenerateDataKeyWithoutPlaintext"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "kms_access" {
  count = var.enable_kms_access ? 1 : 0

  name   = "kms-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.kms_access[0].json
}

# =============================================================================
# Neptune Graph Access Policy
# =============================================================================
# Required for Neptune Analytics Graph management.
# Implemented as an inline policy (aws_iam_role_policy) to avoid hitting the
# PoliciesPerRole quota of 10 managed policies per IAM role.

data "aws_iam_policy_document" "neptune_graph_access" {
  count = var.enable_neptune_graph_access ? 1 : 0

  # Read-only Neptune Analytics actions - List/Get require wildcard (no resource-level filter in AWS IAM)
  statement {
    sid    = "NeptuneGraphReadOnly"
    effect = "Allow"
    actions = [
      "neptune-graph:GetGraph",
      "neptune-graph:ListGraphs",
      "neptune-graph:ListTagsForResource",
      "neptune-graph:GetGraphSnapshot",
      "neptune-graph:ListGraphSnapshots",
      "neptune-graph:GetGraphSummary",
      "neptune-graph:GetImportTask",
      "neptune-graph:ListImportTasks",
      "neptune-graph:GetPrivateGraphEndpoint",
      "neptune-graph:ListPrivateGraphEndpoints"
    ]
    resources = ["*"]
  }

  # Write actions scoped to Neptune Analytics graph resources (not unrestricted *)
  statement {
    sid    = "NeptuneGraphWrite"
    effect = "Allow"
    actions = [
      "neptune-graph:CreateGraph",
      "neptune-graph:DeleteGraph",
      "neptune-graph:UpdateGraph",
      "neptune-graph:TagResource",
      "neptune-graph:UntagResource",
      "neptune-graph:CreateGraphSnapshot",
      "neptune-graph:DeleteGraphSnapshot",
      "neptune-graph:RestoreGraphFromSnapshot",
      "neptune-graph:CreateGraphUsingImportTask",
      "neptune-graph:CancelImportTask",
      "neptune-graph:CreatePrivateGraphEndpoint",
      "neptune-graph:DeletePrivateGraphEndpoint"
    ]
    resources = ["arn:aws:neptune-graph:*:*:graph/*"]
  }

  # EC2 Describe actions - require wildcard (AWS IAM does not support resource-level for Describe*)
  statement {
    sid    = "VpcEndpointDescribeForNeptune"
    effect = "Allow"
    actions = [
      "ec2:DescribeVpcEndpoints",
      "ec2:DescribeNetworkInterfaces",
      "ec2:DescribeSecurityGroups",
      "ec2:DescribeSubnets",
      "ec2:DescribeVpcEndpointServices"
    ]
    resources = ["*"]
  }

  # EC2 write actions scoped to VPC endpoint resources
  statement {
    sid    = "VpcEndpointWriteForNeptune"
    effect = "Allow"
    actions = [
      "ec2:CreateVpcEndpoint",
      "ec2:DeleteVpcEndpoints",
      "ec2:ModifyVpcEndpoint"
    ]
    resources = [
      "arn:aws:ec2:*:*:vpc-endpoint/*",
      "arn:aws:ec2:*:*:vpc/*",
      "arn:aws:ec2:*:*:subnet/*",
      "arn:aws:ec2:*:*:security-group/*"
    ]
  }

  # EC2 CreateTags scoped to VPC endpoint resources only
  statement {
    sid     = "VpcEndpointTaggingForNeptune"
    effect  = "Allow"
    actions = ["ec2:CreateTags"]
    resources = ["arn:aws:ec2:*:*:vpc-endpoint/*"]
  }

  # CloudTrail read - requires wildcard (no resource-level support for LookupEvents)
  statement {
    sid    = "CloudTrailLookupForNeptuneDiagnostics"
    effect = "Allow"
    actions = [
      "cloudtrail:LookupEvents"
    ]
    resources = ["*"]
  }

  # Route 53 read actions - List operations require wildcard
  # Neptune acts on behalf of our session (invokedBy: neptune-graph.amazonaws.com)
  # and needs these permissions to complete Step 2 & 3 of endpoint creation.
  statement {
    sid    = "Route53ReadForNeptuneHostedZone"
    effect = "Allow"
    actions = [
      "route53:GetHostedZone",
      "route53:ListHostedZones",
      "route53:ListHostedZonesByName",
      "route53:ListResourceRecordSets",
      "route53:GetChange"
    ]
    resources = ["*"]
  }

  # Route 53 write actions scoped to hosted zone and change resources
  statement {
    sid    = "Route53WriteForNeptuneHostedZone"
    effect = "Allow"
    actions = [
      "route53:CreateHostedZone",
      "route53:DeleteHostedZone",
      "route53:ChangeResourceRecordSets",
      "route53:AssociateVPCWithHostedZone",
      "route53:DisassociateVPCFromHostedZone"
    ]
    resources = [
      "arn:aws:route53:::hostedzone/*",
      "arn:aws:route53:::change/*"
    ]
  }

  # IAM: allow Neptune Analytics to create its Service Linked Role on first graph creation.
  # Neptune automatically invokes iam:CreateServiceLinkedRole for neptune-graph.amazonaws.com
  # when no AWSServiceRoleForNeptuneGraph exists yet in the account.
  # Scoped via condition on iam:AWSServiceName (AWS-recommended pattern for SLR permissions).
  # Note: IAM action prefix is "neptune-graph:" (with hyphen), and the service principal is
  # "neptune-graph.amazonaws.com" (with hyphen) — different from the resource ARN path used in
  # earlier attempts which incorrectly used "neptunegraph.amazonaws.com" (no hyphen).
  statement {
    sid    = "NeptuneServiceLinkedRole"
    effect = "Allow"
    actions = [
      "iam:CreateServiceLinkedRole"
    ]
    resources = ["*"]
    condition {
      test     = "StringLike"
      variable = "iam:AWSServiceName"
      values   = ["neptune-graph.amazonaws.com"]
    }
  }

}

# Managed policy: the neptune_graph_access document is too large for the role's
# 10,240-byte aggregate inline policy limit. Two simpler wildcard policies
# (elb_access, autoscaling_access) were converted to inline to free managed
# policy slots (PoliciesPerRole quota: 10), making room for this managed policy.
resource "aws_iam_policy" "neptune_graph_access" {
  count = var.enable_neptune_graph_access ? 1 : 0

  name        = "${var.role_name}-neptune-graph-access"
  description = "Neptune Analytics Graph management and private endpoint permissions"
  policy      = data.aws_iam_policy_document.neptune_graph_access[0].json

  tags = merge(local.common_tags, {
    Name = "${var.role_name}-neptune-graph-access"
  })
}

resource "aws_iam_role_policy_attachment" "neptune_graph_access" {
  count = var.enable_neptune_graph_access ? 1 : 0

  role       = aws_iam_role.github_actions.name
  policy_arn = aws_iam_policy.neptune_graph_access[0].arn
}

# =============================================================================
# CloudWatch Logs Access Policy
# =============================================================================
# Required for log group management

data "aws_iam_policy_document" "cloudwatch_logs_access" {
  count = var.enable_cloudwatch_logs_access ? 1 : 0

  statement {
    sid    = "CloudWatchLogsAccess"
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:DeleteLogGroup",
      "logs:DescribeLogGroups",
      "logs:PutRetentionPolicy",
      "logs:DeleteRetentionPolicy",
      "logs:TagLogGroup",
      "logs:UntagLogGroup",
      "logs:ListTagsLogGroup",
      "logs:TagResource",
      "logs:UntagResource",
      "logs:ListTagsForResource",
      "logs:PutMetricFilter",
      "logs:DeleteMetricFilter",
      "logs:DescribeMetricFilters",
      "logs:AssociateKmsKey",
      "logs:DisassociateKmsKey",
      "logs:PutResourcePolicy",
      "logs:DeleteResourcePolicy",
      "logs:DescribeResourcePolicies",
      "logs:CreateLogDelivery",
      "logs:DeleteLogDelivery"
    ]
    resources = ["*"]
  }
}

# =============================================================================
# SNS Access Policy
# =============================================================================
# Required for creating alert topics (e.g., CloudWatch alarm notifications)

data "aws_iam_policy_document" "sns_access" {
  count = var.enable_sns_access ? 1 : 0

  statement {
    sid    = "SNSTopicManagement"
    effect = "Allow"
    actions = [
      "sns:CreateTopic",
      "sns:DeleteTopic",
      "sns:GetTopicAttributes",
      "sns:SetTopicAttributes",
      "sns:ListTagsForResource",
      "sns:TagResource",
      "sns:UntagResource",
      "sns:Subscribe",
      "sns:Unsubscribe",
      "sns:GetSubscriptionAttributes",
      "sns:SetSubscriptionAttributes",
      "sns:GetDataProtectionPolicy",
      "sns:PutDataProtectionPolicy"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "sns_access" {
  count = var.enable_sns_access ? 1 : 0

  name   = "sns-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.sns_access[0].json
}

# =============================================================================
# CloudWatch Alarms and Dashboards Access Policy
# =============================================================================
# Required for creating/managing CloudWatch alarms and dashboards

data "aws_iam_policy_document" "cloudwatch_alarms_access" {
  count = var.enable_cloudwatch_alarms_access ? 1 : 0

  statement {
    sid    = "CloudWatchAlarmsAndDashboards"
    effect = "Allow"
    actions = [
      "cloudwatch:PutMetricAlarm",
      "cloudwatch:DeleteAlarms",
      "cloudwatch:DescribeAlarms",
      "cloudwatch:DescribeAlarmsForMetric",
      "cloudwatch:EnableAlarmActions",
      "cloudwatch:DisableAlarmActions",
      "cloudwatch:PutDashboard",
      "cloudwatch:DeleteDashboards",
      "cloudwatch:GetDashboard",
      "cloudwatch:ListDashboards",
      "cloudwatch:ListTagsForResource",
      "cloudwatch:TagResource",
      "cloudwatch:UntagResource"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "cloudwatch_alarms_access" {
  count = var.enable_cloudwatch_alarms_access ? 1 : 0

  name   = "cloudwatch-alarms-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.cloudwatch_alarms_access[0].json
}

resource "aws_iam_role_policy" "cloudwatch_logs_access" {
  count = var.enable_cloudwatch_logs_access ? 1 : 0

  name   = "cloudwatch-logs-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.cloudwatch_logs_access[0].json
}

# =============================================================================
# Route 53 Access Policy
# =============================================================================
# Required for DNS management

data "aws_iam_policy_document" "route53_access" {
  count = var.enable_route53_access ? 1 : 0

  statement {
    sid    = "Route53HostedZones"
    effect = "Allow"
    actions = [
      "route53:GetHostedZone",
      "route53:ListHostedZones",
      "route53:ListHostedZonesByName",
      "route53:ChangeResourceRecordSets",
      "route53:ListResourceRecordSets",
      "route53:GetChange"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "route53_access" {
  count = var.enable_route53_access ? 1 : 0

  name   = "route53-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.route53_access[0].json
}

# =============================================================================
# ACM (Certificate Manager) Access Policy
# =============================================================================
# Required for SSL certificate management

data "aws_iam_policy_document" "acm_access" {
  count = var.enable_acm_access ? 1 : 0

  statement {
    sid    = "ACMCertificateManagement"
    effect = "Allow"
    actions = [
      "acm:DescribeCertificate",
      "acm:ListCertificates",
      "acm:GetCertificate",
      "acm:RequestCertificate",
      "acm:DeleteCertificate",
      "acm:AddTagsToCertificate",
      "acm:RemoveTagsFromCertificate",
      "acm:ListTagsForCertificate"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "acm_access" {
  count = var.enable_acm_access ? 1 : 0

  name   = "acm-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.acm_access[0].json
}

# =============================================================================
# Elastic Load Balancing + Auto Scaling Access Policy (merged inline)
# =============================================================================
# Required for ALB/NLB management and ASG/scaling policies.
#
# IAM limits for a single role:
#   - Max 10 managed policies (soft quota, currently used by 9 others + neptune)
#   - Max 10 inline policies (hard limit, currently used by 9 others)
# ELB and Auto Scaling are both simple single-wildcard policies (~150 bytes each).
# Merging them into ONE inline policy keeps the inline count at exactly 10.
# Each statement is conditionally included via dynamic blocks so the individual
# enable_* variables still work independently.

data "aws_iam_policy_document" "elb_autoscaling_access" {
  count = (var.enable_elb_access || var.enable_autoscaling_access) ? 1 : 0

  dynamic "statement" {
    for_each = var.enable_elb_access ? [1] : []
    content {
      sid       = "ELBManagement"
      effect    = "Allow"
      actions   = ["elasticloadbalancing:*"]
      resources = ["*"]
    }
  }

  dynamic "statement" {
    for_each = var.enable_autoscaling_access ? [1] : []
    content {
      sid       = "AutoScalingAccess"
      effect    = "Allow"
      actions   = ["autoscaling:*"]
      resources = ["*"]
    }
  }

  dynamic "statement" {
    for_each = var.enable_autoscaling_access ? [1] : []
    content {
      sid       = "ApplicationAutoScalingAccess"
      effect    = "Allow"
      actions   = ["application-autoscaling:*"]
      resources = ["*"]
    }
  }
}

resource "aws_iam_role_policy" "elb_autoscaling_access" {
  count = (var.enable_elb_access || var.enable_autoscaling_access) ? 1 : 0

  name   = "${var.role_name}-elb-autoscaling-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.elb_autoscaling_access[0].json
}

# =============================================================================
# WAF Access Policy
# =============================================================================
# Required for AWS WAFv2 Web ACL management on ALB
# Created as Managed Policy (not inline) to avoid inline policy size limits

data "aws_iam_policy_document" "waf_access" {
  count = var.enable_waf_access ? 1 : 0

  statement {
    sid    = "WAFv2Management"
    effect = "Allow"
    actions = [
      "wafv2:CreateWebACL",
      "wafv2:DeleteWebACL",
      "wafv2:GetWebACL",
      "wafv2:UpdateWebACL",
      "wafv2:ListWebACLs",
      "wafv2:AssociateWebACL",
      "wafv2:DisassociateWebACL",
      "wafv2:GetWebACLForResource",
      "wafv2:ListTagsForResource",
      "wafv2:TagResource",
      "wafv2:UntagResource",
      "wafv2:PutLoggingConfiguration",
      "wafv2:GetLoggingConfiguration",
      "wafv2:DeleteLoggingConfiguration",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "waf_access" {
  count = var.enable_waf_access ? 1 : 0

  name        = "${var.role_name}-waf-access"
  description = "WAFv2 Web ACL management permissions"
  policy      = data.aws_iam_policy_document.waf_access[0].json

  tags = merge(local.common_tags, {
    Name = "${var.role_name}-waf-access"
  })
}

resource "aws_iam_role_policy_attachment" "waf_access" {
  count = var.enable_waf_access ? 1 : 0

  role       = aws_iam_role.github_actions.name
  policy_arn = aws_iam_policy.waf_access[0].arn
}


# =============================================================================
# EC2 Launch Template Access Policy
# =============================================================================
# Required for EKS node group management

data "aws_iam_policy_document" "ec2_launch_template_access" {
  count = var.enable_ec2_launch_template_access ? 1 : 0

  statement {
    sid    = "EC2LaunchTemplateAccess"
    effect = "Allow"
    actions = [
      "ec2:CreateLaunchTemplate",
      "ec2:CreateLaunchTemplateVersion",
      "ec2:DeleteLaunchTemplate",
      "ec2:DeleteLaunchTemplateVersions",
      "ec2:DescribeLaunchTemplates",
      "ec2:DescribeLaunchTemplateVersions",
      "ec2:GetLaunchTemplateData",
      "ec2:ModifyLaunchTemplate",
      "ec2:RunInstances",
      "ec2:TerminateInstances",
      "ec2:StartInstances",
      "ec2:StopInstances",
      "ec2:DescribeInstances",
      "ec2:DescribeInstanceAttribute",
      "ec2:DescribeInstanceStatus",
      "ec2:ModifyInstanceAttribute",
      "ec2:DescribeInstanceTypes",
      "ec2:DescribeImages",
      "ec2:DescribeKeyPairs",
      "ec2:DescribeVolumes",
      "ec2:DescribeInstanceCreditSpecifications"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "ec2_launch_template_access" {
  count = var.enable_ec2_launch_template_access ? 1 : 0

  name   = "ec2-launch-template-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.ec2_launch_template_access[0].json
}

# =============================================================================
# Network Access Policy (CloudFormation, Transit Gateway, VPC)
# =============================================================================
# Required for network infrastructure deployment via CloudFormation
# Created as a MANAGED POLICY to avoid inline policy size limits (10KB)

data "aws_iam_policy_document" "network_access" {
  count = var.enable_network_access ? 1 : 0

  # CloudFormation permissions for VPC stack deployment
  statement {
    sid    = "CloudFormationPermissions"
    effect = "Allow"
    actions = [
      "cloudformation:CreateStack",
      "cloudformation:UpdateStack",
      "cloudformation:DeleteStack",
      "cloudformation:DescribeStacks",
      "cloudformation:DescribeStackEvents",
      "cloudformation:DescribeStackResources",
      "cloudformation:GetTemplate",
      "cloudformation:ValidateTemplate",
      "cloudformation:CreateChangeSet",
      "cloudformation:DescribeChangeSet",
      "cloudformation:ExecuteChangeSet",
      "cloudformation:DeleteChangeSet",
      "cloudformation:ListStacks",
      "cloudformation:GetTemplateSummary"
    ]
    resources = [
      "arn:aws:cloudformation:*:${local.aws_account_id}:stack/*"
    ]
  }

  # Transit Gateway management
  statement {
    sid    = "TransitGatewayManagement"
    effect = "Allow"
    actions = [
      "ec2:CreateTransitGateway",
      "ec2:DeleteTransitGateway",
      "ec2:DescribeTransitGateways",
      "ec2:ModifyTransitGateway",
      "ec2:CreateTransitGatewayVpcAttachment",
      "ec2:DeleteTransitGatewayVpcAttachment",
      "ec2:DescribeTransitGatewayVpcAttachments",
      "ec2:ModifyTransitGatewayVpcAttachment",
      "ec2:CreateTransitGatewayPeeringAttachment",
      "ec2:DeleteTransitGatewayPeeringAttachment",
      "ec2:DescribeTransitGatewayPeeringAttachments",
      "ec2:AcceptTransitGatewayPeeringAttachment",
      "ec2:RejectTransitGatewayPeeringAttachment",
      "ec2:CreateTransitGatewayRoute",
      "ec2:DeleteTransitGatewayRoute",
      "ec2:SearchTransitGatewayRoutes",
      "ec2:DescribeTransitGatewayRouteTables",
      "ec2:GetTransitGatewayRouteTableAssociations",
      "ec2:GetTransitGatewayRouteTablePropagations"
    ]
    resources = ["*"]
  }

  # VPC and Route management
  statement {
    sid    = "VPCRouteManagement"
    effect = "Allow"
    actions = [
      "ec2:CreateVpc",
      "ec2:DeleteVpc",
      "ec2:ModifyVpcAttribute",
      "ec2:CreateSubnet",
      "ec2:DeleteSubnet",
      "ec2:ModifySubnetAttribute",
      "ec2:CreateRouteTable",
      "ec2:DeleteRouteTable",
      "ec2:CreateRoute",
      "ec2:DeleteRoute",
      "ec2:ReplaceRoute",
      "ec2:AssociateRouteTable",
      "ec2:DisassociateRouteTable",
      "ec2:CreateInternetGateway",
      "ec2:DeleteInternetGateway",
      "ec2:AttachInternetGateway",
      "ec2:DetachInternetGateway",
      "ec2:CreateNatGateway",
      "ec2:DeleteNatGateway",
      "ec2:AllocateAddress",
      "ec2:ReleaseAddress",
      "ec2:AssociateAddress",
      "ec2:DisassociateAddress",
      "ec2:CreateFlowLogs",
      "ec2:DeleteFlowLogs",
      "ec2:DescribeFlowLogs",
      "ec2:CreateSecurityGroup",
      "ec2:DeleteSecurityGroup",
      "ec2:CreateTags",
      "ec2:DeleteTags"
    ]
    resources = ["*"]
  }

  # VPC Flow Logs - IAM Role management (required by CloudFormation)
  statement {
    sid    = "FlowLogsIAMRoleManagement"
    effect = "Allow"
    actions = [
      "iam:CreateRole",
      "iam:DeleteRole",
      "iam:GetRole",
      "iam:PutRolePolicy",
      "iam:DeleteRolePolicy",
      "iam:GetRolePolicy",
      "iam:AttachRolePolicy",
      "iam:DetachRolePolicy",
      "iam:TagRole",
      "iam:UntagRole",
      "iam:PassRole"
    ]
    resources = [
      "arn:aws:iam::${local.aws_account_id}:role/*-VPCFlowLogRole-*",
      "arn:aws:iam::${local.aws_account_id}:role/*VPCFlowLog*"
    ]
  }

  # CloudWatch Logs for VPC Flow Logs
  statement {
    sid    = "FlowLogsCloudWatchManagement"
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:DeleteLogGroup",
      "logs:DescribeLogGroups",
      "logs:PutRetentionPolicy",
      "logs:DeleteRetentionPolicy",
      "logs:TagLogGroup",
      "logs:UntagLogGroup",
      "logs:TagResource",
      "logs:UntagResource",
      "logs:ListTagsForResource",
      "logs:PutResourcePolicy",
      "logs:DeleteResourcePolicy",
      "logs:DescribeResourcePolicies",
      "logs:CreateLogDelivery",
      "logs:DeleteLogDelivery",
    ]
    resources = ["*"]
  }
}

# Create as Managed Policy (not inline) to avoid 10KB limit
resource "aws_iam_policy" "network_access" {
  count = var.enable_network_access ? 1 : 0

  name        = "${var.role_name}-network-access"
  description = "Network infrastructure permissions (CloudFormation, Transit Gateway, VPC)"
  policy      = data.aws_iam_policy_document.network_access[0].json

  tags = merge(local.common_tags, {
    Name = "${var.role_name}-network-access"
  })
}

resource "aws_iam_role_policy_attachment" "network_access" {
  count = var.enable_network_access ? 1 : 0

  role       = aws_iam_role.github_actions.name
  policy_arn = aws_iam_policy.network_access[0].arn
}

# =============================================================================
# Serverless Services Access Policy (SQS, EventBridge, Lambda)
# =============================================================================
# Serverless + CDN Access Policy (Managed)
# =============================================================================
# Combined into a single managed policy to stay within the PoliciesPerRole
# quota (default 10 managed policies per role).
#
# Use cases:
# - SQS: Dynatrace S3 log forwarder DLQ
# - EventBridge: S3 event routing rules
# - Lambda: Dynatrace S3 log forwarder function
# - CloudFront: Marketplace CDN distribution
#
# STATE MIGRATION: If upgrading from the previous per-service inline policies
# (sqs_access, eventbridge_access, lambda_access), run:
#   tofu state rm 'aws_iam_role_policy.sqs_access[0]'
#   tofu state rm 'aws_iam_role_policy.eventbridge_access[0]'
#   tofu state rm 'aws_iam_role_policy.lambda_access[0]'
# before apply to avoid a brief permission gap during destroy/create.
#
# Resource patterns use *-riai-* to cover all environments served by this
# account-level role (e.g., demo01-riai-*, demo02-riai-*, prod01-riai-*).

data "aws_iam_policy_document" "serverless_access" {
  statement {
    sid    = "SQSManagement"
    effect = "Allow"
    actions = [
      "sqs:CreateQueue",
      "sqs:DeleteQueue",
      "sqs:GetQueueAttributes",
      "sqs:SetQueueAttributes",
      "sqs:GetQueueUrl",
      "sqs:ListQueueTags",
      "sqs:TagQueue",
      "sqs:UntagQueue"
    ]
    resources = ["arn:aws:sqs:*:${local.aws_account_id}:*-riai-*"]
  }

  statement {
    sid    = "EventBridgeManagement"
    effect = "Allow"
    actions = [
      "events:PutRule",
      "events:DeleteRule",
      "events:DescribeRule",
      "events:PutTargets",
      "events:RemoveTargets",
      "events:ListTargetsByRule",
      "events:ListTagsForResource",
      "events:TagResource",
      "events:UntagResource"
    ]
    resources = ["arn:aws:events:*:${local.aws_account_id}:rule/*-riai-*"]
  }

  statement {
    sid    = "LambdaManagement"
    effect = "Allow"
    actions = [
      "lambda:*"
    ]
    resources = ["arn:aws:lambda:*:${local.aws_account_id}:function:*-riai-*"]
  }

  statement {
    sid    = "LambdaEventSourceMapping"
    effect = "Allow"
    # Event source mappings use UUID-based ARNs that cannot be predicted at
    # policy creation time, so Resource "*" is required by AWS.
    actions = [
      "lambda:*"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "CloudFrontCDNManagement"
    effect = "Allow"
    actions = [
      "cloudfront:CreatePublicKey",
      "cloudfront:GetPublicKey",
      "cloudfront:GetPublicKeyConfig",
      "cloudfront:DeletePublicKey",
      "cloudfront:UpdatePublicKey",
      "cloudfront:ListPublicKeys",
      "cloudfront:CreateKeyGroup",
      "cloudfront:GetKeyGroup",
      "cloudfront:GetKeyGroupConfig",
      "cloudfront:DeleteKeyGroup",
      "cloudfront:UpdateKeyGroup",
      "cloudfront:ListKeyGroups",
      "cloudfront:CreateOriginAccessControl",
      "cloudfront:GetOriginAccessControl",
      "cloudfront:GetOriginAccessControlConfig",
      "cloudfront:DeleteOriginAccessControl",
      "cloudfront:UpdateOriginAccessControl",
      "cloudfront:ListOriginAccessControls",
      "cloudfront:CreateOriginRequestPolicy",
      "cloudfront:GetOriginRequestPolicy",
      "cloudfront:GetOriginRequestPolicyConfig",
      "cloudfront:DeleteOriginRequestPolicy",
      "cloudfront:UpdateOriginRequestPolicy",
      "cloudfront:CreateResponseHeadersPolicy",
      "cloudfront:GetResponseHeadersPolicy",
      "cloudfront:GetResponseHeadersPolicyConfig",
      "cloudfront:DeleteResponseHeadersPolicy",
      "cloudfront:UpdateResponseHeadersPolicy",
      "cloudfront:CreateDistribution",
      "cloudfront:GetDistribution",
      "cloudfront:GetDistributionConfig",
      "cloudfront:UpdateDistribution",
      "cloudfront:DeleteDistribution",
      "cloudfront:ListDistributions",
      "cloudfront:TagResource",
      "cloudfront:UntagResource",
      "cloudfront:ListTagsForResource"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "serverless_access" {
  name        = "${var.role_name}-serverless-access"
  description = "SQS, EventBridge, Lambda, and CloudFront CDN management permissions"
  policy      = data.aws_iam_policy_document.serverless_access.json

  tags = merge(local.common_tags, {
    Name = "${var.role_name}-serverless-access"
  })
}

resource "aws_iam_role_policy_attachment" "serverless_access" {
  role       = aws_iam_role.github_actions.name
  policy_arn = aws_iam_policy.serverless_access.arn
}

# =============================================================================
# CodeArtifact Access Policy (npm and PyPI Registries)
# =============================================================================
# Read access: authenticate and install npm and Python (PyPI) packages from CodeArtifact.
# Publish access: additionally allows publishing new package versions.
#
# sts:GetServiceBearerToken is required to exchange the AWS token for a
# CodeArtifact auth token; the condition scopes it strictly to CodeArtifact
# to prevent misuse of the bearer-token action for other services.

locals {
  codeartifact_domain_owner   = coalesce(var.codeartifact_domain_owner, local.aws_account_id)
  codeartifact_domain_arn     = "arn:${local.aws_partition}:codeartifact:${local.aws_region}:${local.codeartifact_domain_owner}:domain/${var.codeartifact_domain_name}"
  codeartifact_npm_repo_arn   = "arn:${local.aws_partition}:codeartifact:${local.aws_region}:${local.codeartifact_domain_owner}:repository/${var.codeartifact_domain_name}/${var.codeartifact_repository_name}"
  codeartifact_pypi_repo_arn  = "arn:${local.aws_partition}:codeartifact:${local.aws_region}:${local.codeartifact_domain_owner}:repository/${var.codeartifact_domain_name}/${var.codeartifact_pypi_repository_name}"
  # ARN patterns for both npm and PyPI packages. Two entries per format cover
  # scoped (@scope/pkg) and unscoped package wildcards.
  codeartifact_pkg_arns = [
    # npm packages (scoped and unscoped)
    "arn:${local.aws_partition}:codeartifact:${local.aws_region}:${local.codeartifact_domain_owner}:package/${var.codeartifact_domain_name}/${var.codeartifact_repository_name}/npm/*/*",
    "arn:${local.aws_partition}:codeartifact:${local.aws_region}:${local.codeartifact_domain_owner}:package/${var.codeartifact_domain_name}/${var.codeartifact_repository_name}/npm//*",
    # PyPI packages
    "arn:${local.aws_partition}:codeartifact:${local.aws_region}:${local.codeartifact_domain_owner}:package/${var.codeartifact_domain_name}/${var.codeartifact_pypi_repository_name}/pypi/*/*",
    "arn:${local.aws_partition}:codeartifact:${local.aws_region}:${local.codeartifact_domain_owner}:package/${var.codeartifact_domain_name}/${var.codeartifact_pypi_repository_name}/pypi//*"
  ]
}

data "aws_iam_policy_document" "codeartifact_read_access" {
  count = var.enable_codeartifact_read_access || var.enable_codeartifact_publish_access ? 1 : 0

  statement {
    sid       = "CodeArtifactGetToken"
    effect    = "Allow"
    actions   = ["codeartifact:GetAuthorizationToken"]
    resources = [local.codeartifact_domain_arn]
  }

  statement {
    sid       = "STSGetServiceBearerToken"
    effect    = "Allow"
    actions   = ["sts:GetServiceBearerToken"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "sts:AWSServiceName"
      values   = ["codeartifact.amazonaws.com"]
    }
  }

  statement {
    sid    = "CodeArtifactReadPackages"
    effect = "Allow"
    actions = [
      "codeartifact:GetRepositoryEndpoint",
      "codeartifact:ReadFromRepository",
      "codeartifact:GetPackageVersionAsset",
      "codeartifact:GetPackageVersionReadme",
      "codeartifact:ListPackages",
      "codeartifact:ListPackageVersions",
      "codeartifact:ListPackageVersionAssets",
      "codeartifact:ListPackageVersionDependencies",
      "codeartifact:DescribePackageVersion",
      "codeartifact:DescribeRepository"
    ]
    resources = concat([local.codeartifact_npm_repo_arn, local.codeartifact_pypi_repo_arn], local.codeartifact_pkg_arns)
  }
}

resource "aws_iam_role_policy" "codeartifact_read_access" {
  count = var.enable_codeartifact_read_access || var.enable_codeartifact_publish_access ? 1 : 0

  name   = "codeartifact-read-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.codeartifact_read_access[0].json
}

data "aws_iam_policy_document" "codeartifact_publish_access" {
  count = var.enable_codeartifact_publish_access ? 1 : 0

  statement {
    sid    = "CodeArtifactPublishPackages"
    effect = "Allow"
    actions = [
      "codeartifact:PublishPackageVersion",
      "codeartifact:PutPackageMetadata",
      "codeartifact:PutPackageOriginConfiguration",
      "codeartifact:UpdatePackageVersionsStatus"
    ]
    resources = concat([local.codeartifact_npm_repo_arn, local.codeartifact_pypi_repo_arn], local.codeartifact_pkg_arns)
  }
}

resource "aws_iam_role_policy" "codeartifact_publish_access" {
  count = var.enable_codeartifact_publish_access ? 1 : 0

  name   = "codeartifact-publish-access"
  role   = aws_iam_role.github_actions.name
  policy = data.aws_iam_policy_document.codeartifact_publish_access[0].json
}
