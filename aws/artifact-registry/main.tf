# =============================================================================
# Build-Once-Deploy-Many Infrastructure
# =============================================================================
# This Terraform module creates the infrastructure needed for the
# build-once-deploy-many strategy:
#
# 1. S3 bucket for storing deployment artifacts (manifests, Helm charts)
# 2. IAM roles for GitHub Actions with standard names:
#    - github-actions-s3-read: Read artifacts from S3
#    - github-actions-s3-write: Write artifacts to S3
#    - github-actions-ecr-read: Read images from ECR (for promotions)
#    - github-actions-ecr-push: Push images to ECR (for promotions)
#    - github-actions-deploy-eks: Deploy to EKS clusters
#
# Deploy this module in the master/artifact-source account that hosts the
# shared S3 artifact bucket and ECR repositories. Other participating accounts
# access these resources cross-account, and the standardized role names allow
# workflows to derive ARNs from account IDs.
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

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "dev"
}

variable "project_name" {
  description = "Project name for resource naming"
  type        = string
  default     = "riai"
}

variable "master_account_id" {
  description = "AWS Account ID for the master account (where ECR and S3 reside). Defaults to current account."
  type        = string
  default     = null
}

variable "secondary_account_ids" {
  description = "List of AWS Account IDs that need cross-account access to artifacts"
  type        = list(string)
  default     = []
}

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

variable "github_repos_build" {
  description = "List of GitHub repositories allowed to build and publish artifacts"
  type        = list(string)
  default     = [
    "312826_architecture_blueprints",
    "312826_*"  # Wildcard for application repos
  ]
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}

variable "codeartifact_domain_name" {
  description = "Name for the CodeArtifact domain hosting npm packages"
  type        = string
  default     = "riai"
}

variable "codeartifact_npm_repo_name" {
  description = "Name for the internal npm package repository in CodeArtifact"
  type        = string
  default     = "npm-internal"
}

variable "enable_npm_upstream" {
  description = "Create a proxy repository for the public npm registry (npmjs.org). Allows internal and public packages to be resolved from a single registry URL."
  type        = bool
  default     = true
}

variable "codeartifact_pypi_repo_name" {
  description = "Name for the internal PyPI package repository in CodeArtifact"
  type        = string
  default     = "pypi-internal"
}

variable "enable_pypi_upstream" {
  description = "Create a proxy repository for the public PyPI registry (pypi.org). Allows internal and public packages to be resolved from a single registry URL."
  type        = bool
  default     = true
}

locals {
  bucket_name = "${var.project_name}-deployment-artifacts"
  
  # Use provided master account or default to current account
  master_account_id = coalesce(var.master_account_id, data.aws_caller_identity.current.account_id)
  
  # Filter out the master account and empty/invalid account IDs
  cross_account_ids = [
    for id in var.secondary_account_ids : id
    if id != local.master_account_id && id != "" && length(id) == 12 && can(regex("^[0-9]+$", id))
  ]
  
  common_tags = merge(var.tags, {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "terraform"
    Purpose     = "build-once-deploy-many"
  })
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# =============================================================================
# S3 BUCKET FOR ARTIFACTS
# =============================================================================

resource "aws_s3_bucket" "artifacts" {
  bucket = local.bucket_name
  
  tags = merge(local.common_tags, {
    Name = local.bucket_name
  })
}

resource "aws_s3_bucket_versioning" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  
  rule {
    id     = "cleanup-old-versions"
    status = "Enabled"
    
    # Apply to all objects
    filter {}
    
    # Keep non-current versions for 90 days (for rollback)
    noncurrent_version_expiration {
      noncurrent_days = 90
    }
    
    # Clean up incomplete multipart uploads
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
  
  rule {
    id     = "transition-old-artifacts"
    status = "Enabled"
    
    filter {
      prefix = "applications/"
    }
    
    # Move old artifacts to cheaper storage after 180 days
    transition {
      days          = 180
      storage_class = "STANDARD_IA"
    }
    
    # Archive very old artifacts
    transition {
      days          = 365
      storage_class = "GLACIER"
    }
  }
}

# =============================================================================
# S3 BUCKET POLICY - Cross-Account Access
# =============================================================================

resource "aws_s3_bucket_policy" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      # Cross-account read access (only if secondary accounts exist)
      length(local.cross_account_ids) > 0 ? [
        {
          Sid    = "AllowCrossAccountRead"
          Effect = "Allow"
          Principal = {
            AWS = [for id in local.cross_account_ids : "arn:aws:iam::${id}:root"]
          }
          Action = [
            "s3:GetObject",
            "s3:GetObjectVersion",
            "s3:ListBucket",
            "s3:GetBucketLocation"
          ]
          Resource = [
            aws_s3_bucket.artifacts.arn,
            "${aws_s3_bucket.artifacts.arn}/*"
          ]
        }
      ] : [],
      # Always deny insecure transport
      [
        {
          Sid    = "DenyInsecureTransport"
          Effect = "Deny"
          Principal = "*"
          Action = "s3:*"
          Resource = [
            aws_s3_bucket.artifacts.arn,
            "${aws_s3_bucket.artifacts.arn}/*"
          ]
          Condition = {
            Bool = {
              "aws:SecureTransport" = "false"
            }
          }
        }
      ]
    )
  })
}

# =============================================================================
# GITHUB OIDC PROVIDER
# =============================================================================

data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

# Create if not exists (uncomment if needed)
# resource "aws_iam_openid_connect_provider" "github" {
#   url             = "https://token.actions.githubusercontent.com"
#   client_id_list  = ["sts.amazonaws.com"]
#   thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1"]
# }

# =============================================================================
# IAM ROLE - GitHub Actions S3 Read
# =============================================================================

resource "aws_iam_role" "github_actions_s3_read" {
  name = "github-actions-s3-read"
  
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
  
  tags = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_s3_read" {
  name = "s3-read"
  role = aws_iam_role.github_actions_s3_read.id
  
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:GetObjectVersion",
          "s3:ListBucket",
          "s3:GetBucketLocation"
        ]
        Resource = [
          aws_s3_bucket.artifacts.arn,
          "${aws_s3_bucket.artifacts.arn}/*"
        ]
      }
    ]
  })
}

# =============================================================================
# IAM ROLE - GitHub Actions S3 Write (for build workflows)
# =============================================================================

resource "aws_iam_role" "github_actions_s3_write" {
  name = "github-actions-s3-write"
  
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
            "token.actions.githubusercontent.com:sub" = [
              for repo in var.github_repos_build : "repo:${var.github_org}/${repo}:*"
            ]
          }
        }
      }
    ]
  })
  
  tags = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_s3_write" {
  name = "s3-write"
  role = aws_iam_role.github_actions_s3_write.id
  
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:GetObjectVersion",
          "s3:ListBucket",
          "s3:GetBucketLocation",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = [
          aws_s3_bucket.artifacts.arn,
          "${aws_s3_bucket.artifacts.arn}/*"
        ]
      }
    ]
  })
}

# =============================================================================
# IAM ROLE - GitHub Actions ECR Read (for promote workflow)
# =============================================================================

resource "aws_iam_role" "github_actions_ecr_read" {
  name = "github-actions-ecr-read"
  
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
  
  tags = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_ecr_read" {
  name = "ecr-read"
  role = aws_iam_role.github_actions_ecr_read.id
  
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
          "ecr:DescribeRepositories",
          "ecr:DescribeImages",
          "ecr:ListImages"
        ]
        Resource = "arn:aws:ecr:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:repository/*"
      }
    ]
  })
}

# =============================================================================
# IAM ROLE - GitHub Actions ECR Push (for build workflows)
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
            "token.actions.githubusercontent.com:sub" = [
              for repo in var.github_repos_build : "repo:${var.github_org}/${repo}:*"
            ]
          }
        }
      }
    ]
  })
  
  tags = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_ecr_push" {
  name = "ecr-push"
  role = aws_iam_role.github_actions_ecr_push.id
  
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken"
        ]
        Resource = "*"
      },
      {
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
          "ecr:TagResource",
          "ecr:PutLifecyclePolicy"
        ]
        Resource = "arn:aws:ecr:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:repository/*"
      },
      {
        Effect = "Allow"
        Action = [
          "ecr:CreateRepository"
        ]
        Resource = "*"
      }
    ]
  })
}


# =============================================================================
# IAM ROLE - GitHub Actions Deploy (for EKS deployments)
# =============================================================================

resource "aws_iam_role" "github_actions_deploy" {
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
  
  tags = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_deploy" {
  name = "eks-deploy"
  role = aws_iam_role.github_actions_deploy.id
  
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
# CODEARTIFACT - npm Registry
# =============================================================================

resource "aws_codeartifact_domain" "main" {
  domain = var.codeartifact_domain_name

  tags = merge(local.common_tags, {
    Name = var.codeartifact_domain_name
  })
}

# Proxy repository for the public npm registry — allows resolving public
# packages through CodeArtifact when consume via the internal registry URL.
resource "aws_codeartifact_repository" "npm_upstream" {
  count      = var.enable_npm_upstream ? 1 : 0
  domain     = aws_codeartifact_domain.main.domain
  repository = "npm-public"

  external_connections {
    external_connection_name = "public:npmjs"
  }

  tags = merge(local.common_tags, {
    Name = "npm-public"
  })
}

resource "aws_codeartifact_repository" "npm_internal" {
  domain     = aws_codeartifact_domain.main.domain
  repository = var.codeartifact_npm_repo_name

  dynamic "upstream" {
    for_each = var.enable_npm_upstream ? [1] : []
    content {
      repository_name = aws_codeartifact_repository.npm_upstream[0].repository
    }
  }

  tags = merge(local.common_tags, {
    Name = var.codeartifact_npm_repo_name
  })
}

# Proxy repository for the public PyPI registry — allows resolving public
# packages through CodeArtifact when consumed via the internal registry URL.
resource "aws_codeartifact_repository" "pypi_upstream" {
  count      = var.enable_pypi_upstream ? 1 : 0
  domain     = aws_codeartifact_domain.main.domain
  repository = "pypi-public"

  external_connections {
    external_connection_name = "public:pypi"
  }

  tags = merge(local.common_tags, {
    Name = "pypi-public"
  })
}

resource "aws_codeartifact_repository" "pypi_internal" {
  domain     = aws_codeartifact_domain.main.domain
  repository = var.codeartifact_pypi_repo_name

  dynamic "upstream" {
    for_each = var.enable_pypi_upstream ? [1] : []
    content {
      repository_name = aws_codeartifact_repository.pypi_upstream[0].repository
    }
  }

  tags = merge(local.common_tags, {
    Name = var.codeartifact_pypi_repo_name
  })
}

# Domain policy: grants cross-account principals the ability to get an auth
# token for this domain (needed to authenticate before installing packages).
resource "aws_codeartifact_domain_permissions_policy" "main" {
  count  = length(local.cross_account_ids) > 0 ? 1 : 0
  domain = aws_codeartifact_domain.main.domain

  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "CrossAccountDomainAccess"
        Effect = "Allow"
        Principal = {
          AWS = [for id in local.cross_account_ids : "arn:aws:iam::${id}:root"]
        }
        Action = [
          "codeartifact:GetAuthorizationToken",
          "codeartifact:GetDomainPermissionsPolicy",
          "codeartifact:ListRepositoriesInDomain",
          "codeartifact:DescribeDomain"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_codeartifact_repository_permissions_policy" "npm_internal" {
  count      = length(local.cross_account_ids) > 0 ? 1 : 0
  domain     = aws_codeartifact_domain.main.domain
  repository = aws_codeartifact_repository.npm_internal.repository

  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "CrossAccountReadAccess"
        Effect = "Allow"
        Principal = {
          AWS = [for id in local.cross_account_ids : "arn:aws:iam::${id}:root"]
        }
        Action = [
          "codeartifact:ReadFromRepository",
          "codeartifact:GetRepositoryEndpoint",
          "codeartifact:ListPackages",
          "codeartifact:ListPackageVersions",
          "codeartifact:ListPackageVersionAssets",
          "codeartifact:ListPackageVersionDependencies",
          "codeartifact:DescribePackageVersion",
          "codeartifact:DescribeRepository",
          "codeartifact:GetPackageVersionAsset",
          "codeartifact:GetPackageVersionReadme"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_codeartifact_repository_permissions_policy" "pypi_internal" {
  count      = length(local.cross_account_ids) > 0 ? 1 : 0
  domain     = aws_codeartifact_domain.main.domain
  repository = aws_codeartifact_repository.pypi_internal.repository

  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "CrossAccountReadAccess"
        Effect = "Allow"
        Principal = {
          AWS = [for id in local.cross_account_ids : "arn:aws:iam::${id}:root"]
        }
        Action = [
          "codeartifact:ReadFromRepository",
          "codeartifact:GetRepositoryEndpoint",
          "codeartifact:ListPackages",
          "codeartifact:ListPackageVersions",
          "codeartifact:ListPackageVersionAssets",
          "codeartifact:ListPackageVersionDependencies",
          "codeartifact:DescribePackageVersion",
          "codeartifact:DescribeRepository",
          "codeartifact:GetPackageVersionAsset",
          "codeartifact:GetPackageVersionReadme"
        ]
        Resource = "*"
      }
    ]
  })
}

# =============================================================================
# IAM ROLE - GitHub Actions Deploy (for CodeArtifacts publish)
# =============================================================================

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
        Resource = aws_codeartifact_domain.main.arn
      },
      {
        Sid      = "STSGetServiceBearerToken"
        Effect   = "Allow"
        Action   = ["sts:GetServiceBearerToken"]
        Resource = "*"
        Condition = {
          StringEquals = {
            "sts:AWSServiceName" = "codeartifact.amazonaws.com"
          }
        }
      },
      {
        Sid    = "CodeArtifactPackages"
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
          "codeartifact:DescribeRepository",
          "codeartifact:PublishPackageVersion",
          "codeartifact:PutPackageMetadata",
          "codeartifact:PutPackageOriginConfiguration",
          "codeartifact:UpdatePackageVersionsStatus"
        ]
        Resource = concat(
          [aws_codeartifact_repository.npm_internal.arn],
          [aws_codeartifact_repository.pypi_internal.arn],
          local.codeartifact_pkg_arns
        )
      }
    ]
  })
}

# The npm endpoint URL follows a deterministic pattern — no API call needed.
# Using a data source here would cause `tofu plan` to fail on first run because
# the domain doesn't exist in AWS yet when its name input is a known constant.
locals {
  codeartifact_npm_endpoint = "https://${var.codeartifact_domain_name}-${data.aws_caller_identity.current.account_id}.d.codeartifact.${data.aws_region.current.name}.amazonaws.com/npm/${var.codeartifact_npm_repo_name}/"
  codeartifact_pypi_endpoint = "https://${var.codeartifact_domain_name}-${data.aws_caller_identity.current.account_id}.d.codeartifact.${data.aws_region.current.name}.amazonaws.com/pypi/${var.codeartifact_pypi_repo_name}/simple/"

  # Package ARNs derived from the repository ARN — used to scope read/publish permissions.
  # Two entries per format cover scoped-package wildcard quirks.
  codeartifact_pkg_arns = [
    # npm packages (scoped and unscoped)
    "${replace(aws_codeartifact_repository.npm_internal.arn, ":repository/", ":package/")}/npm/*/*",
    "${replace(aws_codeartifact_repository.npm_internal.arn, ":repository/", ":package/")}/npm//*",
    # pypi packages
    "${replace(aws_codeartifact_repository.pypi_internal.arn, ":repository/", ":package/")}/pypi/*/*",
    "${replace(aws_codeartifact_repository.pypi_internal.arn, ":repository/", ":package/")}/pypi//*",
  ]
}

# =============================================================================
# OUTPUTS
# =============================================================================

output "master_account_id" {
  description = "AWS Account ID of the master account (where artifacts reside)"
  value       = local.master_account_id
}

output "secondary_account_ids" {
  description = "List of secondary AWS Account IDs with cross-account access"
  value       = local.cross_account_ids
}

output "artifacts_bucket_name" {
  description = "Name of the S3 bucket for deployment artifacts"
  value       = aws_s3_bucket.artifacts.id
}

output "artifacts_bucket_arn" {
  description = "ARN of the S3 bucket for deployment artifacts"
  value       = aws_s3_bucket.artifacts.arn
}

output "github_actions_s3_read_role_arn" {
  description = "ARN of the IAM role for GitHub Actions S3 read access"
  value       = aws_iam_role.github_actions_s3_read.arn
}

output "github_actions_s3_write_role_arn" {
  description = "ARN of the IAM role for GitHub Actions S3 write access"
  value       = aws_iam_role.github_actions_s3_write.arn
}

output "github_actions_ecr_read_role_arn" {
  description = "ARN of the IAM role for GitHub Actions ECR read access"
  value       = aws_iam_role.github_actions_ecr_read.arn
}

output "github_actions_ecr_push_role_arn" {
  description = "ARN of the IAM role for GitHub Actions ECR push access"
  value       = aws_iam_role.github_actions_ecr_push.arn
}

output "github_actions_deploy_role_arn" {
  description = "ARN of the IAM role for GitHub Actions EKS deployment"
  value       = aws_iam_role.github_actions_deploy.arn
}

# Standard role names (for reference in CI/CD workflows)
output "standard_role_names" {
  description = "Standard IAM role names used by CI/CD workflows"
  value = {
    s3_read   = "github-actions-s3-read"
    s3_write  = "github-actions-s3-write"
    ecr_read  = "github-actions-ecr-read"
    ecr_push  = "github-actions-ecr-push"
    deploy    = "github-actions-deploy-eks"
  }
}

output "codeartifact_domain_name" {
  description = "CodeArtifact domain name"
  value       = aws_codeartifact_domain.main.domain
}

output "codeartifact_domain_arn" {
  description = "CodeArtifact domain ARN"
  value       = aws_codeartifact_domain.main.arn
}

output "codeartifact_npm_repo_name" {
  description = "CodeArtifact internal npm repository name"
  value       = aws_codeartifact_repository.npm_internal.repository
}

output "codeartifact_npm_repo_arn" {
  description = "CodeArtifact internal npm repository ARN"
  value       = aws_codeartifact_repository.npm_internal.arn
}

output "codeartifact_npm_endpoint" {
  description = "CodeArtifact npm registry endpoint URL — use as the registry in .npmrc for your internal package scope"
  value       = local.codeartifact_npm_endpoint
}

output "codeartifact_pypi_repo_name" {
  description = "CodeArtifact internal PyPI repository name"
  value       = aws_codeartifact_repository.pypi_internal.repository
}

output "codeartifact_pypi_repo_arn" {
  description = "CodeArtifact internal PyPI repository ARN"
  value       = aws_codeartifact_repository.pypi_internal.arn
}

output "codeartifact_pypi_endpoint" {
  description = "CodeArtifact PyPI registry endpoint URL — use as the index URL in pip.conf or with pip install --index-url"
  value       = local.codeartifact_pypi_endpoint
}
