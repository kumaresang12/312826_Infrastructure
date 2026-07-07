# =============================================================================
# Canvas IDE Submodule - Main Configuration
# =============================================================================
# This submodule creates the S3 bucket and IRSA role for the Canvas IDE
# (VSCode extension) backend service.
# =============================================================================

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.26"  # Previous: ~> 5.0 (upgraded for aws_neptunegraph_graph support)
    }
  }
}

# =============================================================================
# Local Values
# =============================================================================

locals {
  ssm_prefix            = "/${var.environment_name}/riai"
  vscode_uploads_bucket = "riai-${var.environment_name}-vscode-uploads"

  module_tags = merge(var.tags, {
    Application = "canvas-ide"
  })
}

# =============================================================================
# Data Sources
# =============================================================================

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

data "aws_ssm_parameter" "eks_oidc_provider_arn" {
  name = "${local.ssm_prefix}/eks/oidc_provider_arn"
}

data "aws_ssm_parameter" "eks_oidc_provider_url" {
  name = "${local.ssm_prefix}/eks/oidc_provider_url"
}

locals {
  eks_oidc_provider_arn = data.aws_ssm_parameter.eks_oidc_provider_arn.value
  eks_oidc_provider_url = data.aws_ssm_parameter.eks_oidc_provider_url.value
  oidc_issuer_id        = replace(local.eks_oidc_provider_url, "https://", "")
}

# =============================================================================
# S3 Bucket: VSCode Extension Uploads
# =============================================================================

resource "aws_s3_bucket" "vscode_uploads" {
  bucket = local.vscode_uploads_bucket

  tags = merge(local.module_tags, {
    Name        = local.vscode_uploads_bucket
    Description = "Canvas IDE VSCode extension file uploads"
  })
}

resource "aws_s3_bucket_server_side_encryption_configuration" "vscode_uploads" {
  bucket = aws_s3_bucket.vscode_uploads.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "vscode_uploads" {
  bucket = aws_s3_bucket.vscode_uploads.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# =============================================================================
# S3 Bucket Policy: Enforce SSL
# =============================================================================

resource "aws_s3_bucket_policy" "vscode_uploads" {
  bucket = aws_s3_bucket.vscode_uploads.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "ForceSSLOnlyAccess"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.vscode_uploads.arn,
          "${aws_s3_bucket.vscode_uploads.arn}/*"
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      }
    ]
  })
}

# =============================================================================
# IRSA: IAM Role for Canvas IDE Service Account
# =============================================================================

resource "aws_iam_role" "canvas_ide" {
  name = "${var.environment_name}-canvas-ide-irsa"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = local.eks_oidc_provider_arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${local.oidc_issuer_id}:sub" = "system:serviceaccount:${var.canvas_ide_namespace}:${var.canvas_ide_service_account_name}"
            "${local.oidc_issuer_id}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-canvas-ide-irsa"
  })
}

# =============================================================================
# IAM Policy: S3 Access for VSCode Uploads
# =============================================================================

data "aws_iam_policy_document" "vscode_uploads" {
  statement {
    sid    = "VSCodeUploadsReadWrite"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
      "s3:DeleteObject"
    ]
    resources = [
      "arn:aws:s3:::${local.vscode_uploads_bucket}/*"
    ]
  }

  statement {
    sid    = "VSCodeUploadsListBucket"
    effect = "Allow"
    actions = [
      "s3:ListBucket"
    ]
    resources = [
      "arn:aws:s3:::${local.vscode_uploads_bucket}"
    ]
  }
}

resource "aws_iam_policy" "vscode_uploads" {
  name        = "${var.environment_name}-canvas-ide-vscode-uploads"
  description = "Allow Canvas IDE pods to read/write to the VSCode uploads bucket"
  policy      = data.aws_iam_policy_document.vscode_uploads.json

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-canvas-ide-vscode-uploads"
  })
}

resource "aws_iam_role_policy_attachment" "vscode_uploads" {
  role       = aws_iam_role.canvas_ide.name
  policy_arn = aws_iam_policy.vscode_uploads.arn
}

# =============================================================================
# SSM Parameters
# =============================================================================

resource "aws_ssm_parameter" "vscode_uploads_bucket" {
  name        = "${local.ssm_prefix}/canvas-ide/vscode_uploads_bucket"
  type        = "String"
  value       = aws_s3_bucket.vscode_uploads.bucket
  description = "S3 bucket name for Canvas IDE VSCode extension uploads"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "irsa_role_arn" {
  name        = "${local.ssm_prefix}/canvas-ide/irsa/role_arn"
  type        = "String"
  value       = aws_iam_role.canvas_ide.arn
  description = "IAM role ARN for Canvas IDE IRSA"

  tags = local.module_tags
}
