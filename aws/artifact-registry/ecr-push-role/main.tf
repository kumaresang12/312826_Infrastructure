# =============================================================================
# Secondary Account Roles for Build-Once-Deploy-Many
# =============================================================================
# Deploy this module in each SECONDARY account (staging, production) to create:
#   - github-actions-ecr-push: Push replicated images during promotion
#   - github-actions-deploy-eks: Deploy to EKS clusters
#
# This is part of the build-once-deploy-many strategy where images are
# replicated from the master account to each secondary account.
# =============================================================================

terraform {
  required_version = ">= 1.5.0"
  
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
  
  backend "s3" {}
}

# =============================================================================
# VARIABLES
# =============================================================================

variable "github_org" {
  description = "GitHub organization name"
  type        = string
  default     = "Accenture-NEU"
}

variable "github_repo_cicd" {
  description = "GitHub repository for CI/CD (centralized deployments)"
  type        = string
  default     = "312826_ci-cd"
}

variable "ecr_repository_prefixes" {
  description = "ECR repository prefixes to allow push access to"
  type        = list(string)
  default     = ["sre-devops/*"]
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}

variable "codeartifact_domain_name" {
  description = "CodeArtifact domain name. Used to scope the GetAuthorizationToken permission."
  type        = string
  default     = "riai"
}

variable "codeartifact_repository_name" {
  description = "CodeArtifact npm repository name. Used to scope package read permissions."
  type        = string
  default     = "npm-internal"
}

variable "codeartifact_domain_owner" {
  description = "AWS account ID that owns the CodeArtifact domain. Defaults to the current account."
  type        = string
  default     = null
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
data "aws_partition" "current" {}

locals {
  codeartifact_domain_owner = coalesce(var.codeartifact_domain_owner, data.aws_caller_identity.current.account_id)
  codeartifact_domain_arn   = "arn:${data.aws_partition.current.partition}:codeartifact:${data.aws_region.current.name}:${local.codeartifact_domain_owner}:domain/${var.codeartifact_domain_name}"
  codeartifact_repo_arn     = "arn:${data.aws_partition.current.partition}:codeartifact:${data.aws_region.current.name}:${local.codeartifact_domain_owner}:repository/${var.codeartifact_domain_name}/${var.codeartifact_repository_name}"
  codeartifact_pkg_arns = [
    "arn:${data.aws_partition.current.partition}:codeartifact:${data.aws_region.current.name}:${local.codeartifact_domain_owner}:package/${var.codeartifact_domain_name}/${var.codeartifact_repository_name}/npm/*/*",
    "arn:${data.aws_partition.current.partition}:codeartifact:${data.aws_region.current.name}:${local.codeartifact_domain_owner}:package/${var.codeartifact_domain_name}/${var.codeartifact_repository_name}/npm//*"
  ]
}

# =============================================================================
# GITHUB OIDC PROVIDER
# =============================================================================

data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

# =============================================================================
# IAM ROLE - GitHub Actions ECR Push
# =============================================================================

resource "aws_iam_role" "github_actions_ecr_push" {
  name = "github-actions-ecr-push"
  
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = data.aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          }
          StringLike = {
            "token.actions.githubusercontent.com:sub" = "repo:${var.github_org}/${var.github_repo_cicd}:*"
          }
        }
      }
    ]
  })
  
  tags = var.tags
}

resource "aws_iam_role_policy" "github_actions_ecr_push" {
  name = "ecr-push"
  role = aws_iam_role.github_actions_ecr_push.id
  
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ECRAuth"
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken"
        ]
        Resource = "*"
      },
      {
        Sid    = "ECRPush"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
          "ecr:PutImage",
          "ecr:InitiateLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload",
          "ecr:DescribeRepositories",
          "ecr:CreateRepository",
          "ecr:DescribeImages",
          "ecr:ListImages"
        ]
        Resource = [
          for prefix in var.ecr_repository_prefixes :
          "arn:aws:ecr:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:repository/${prefix}"
        ]
      }
    ]
  })
}

resource "aws_iam_role_policy" "github_actions_ecr_push_codeartifact_publish" {
  name = "codeartifact-publish"
  role = aws_iam_role.github_actions_ecr_push.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "CodeArtifactGetToken"
        Effect   = "Allow"
        Action   = ["codeartifact:GetAuthorizationToken"]
        Resource = local.codeartifact_domain_arn
      },
      {
        Sid    = "STSGetServiceBearerToken"
        Effect = "Allow"
        Action = ["sts:GetServiceBearerToken"]
        Resource = "*"
        Condition = {
          StringEquals = {
            "sts:AWSServiceName" = "codeartifact.amazonaws.com"
          }
        }
      },
      {
        Sid    = "CodeArtifactReadPackages"
        Effect = "Allow"
        Action = [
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
          "codeartifact:PublishPackageVersion",
          "codeartifact:PutPackageMetadata",
          "codeartifact:PutPackageOriginConfiguration",
          "codeartifact:UpdatePackageVersionsStatus"
        ]
        Resource = concat([local.codeartifact_repo_arn], local.codeartifact_pkg_arns)
      }
    ]
  })
}

# =============================================================================
# IAM ROLE - GitHub Actions Deploy EKS
# =============================================================================

resource "aws_iam_role" "github_actions_deploy_eks" {
  name = "github-actions-deploy-eks"
  
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = data.aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          }
          StringLike = {
            # Allow any environment from the ci-cd repo
            "token.actions.githubusercontent.com:sub" = "repo:${var.github_org}/${var.github_repo_cicd}:environment:*"
          }
        }
      }
    ]
  })
  
  tags = var.tags
}

resource "aws_iam_role_policy" "github_actions_deploy_eks" {
  name = "eks-deploy"
  role = aws_iam_role.github_actions_deploy_eks.id
  
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "EKSAccess"
        Effect = "Allow"
        Action = [
          "eks:DescribeCluster",
          "eks:ListClusters",
          "eks:UpdateClusterConfig"
        ]
        Resource = "*"
      },
      {
        Sid    = "SSMParameterRead"
        Effect = "Allow"
        Action = [
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ssm:GetParametersByPath"
        ]
        Resource = "arn:aws:ssm:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:parameter/*"
      },
      {
        Sid    = "KMSDecryptForSecureString"
        Effect = "Allow"
        Action = [
          "kms:Decrypt"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "kms:ViaService" = "ssm.${data.aws_region.current.name}.amazonaws.com"
          }
        }
      }
    ]
  })
}

# =============================================================================
# OUTPUTS
# =============================================================================

output "github_actions_ecr_push_role_arn" {
  description = "ARN of the IAM role for GitHub Actions ECR push access"
  value       = aws_iam_role.github_actions_ecr_push.arn
}

output "github_actions_deploy_eks_role_arn" {
  description = "ARN of the IAM role for GitHub Actions EKS deployment"
  value       = aws_iam_role.github_actions_deploy_eks.arn
}
