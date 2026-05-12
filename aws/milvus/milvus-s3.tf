# =============================================================================
# S3 Bucket for Milvus Object Storage
# =============================================================================
# Milvus uses S3 for storing vector data segments and indexes
# This replaces the default MinIO installation for production deployments
# =============================================================================

# Generate a unique bucket name if not provided
locals {
  s3_bucket_name = var.s3_bucket_name != "" ? var.s3_bucket_name : "milvus-${var.environment_name}-${random_id.bucket_suffix[0].hex}"
}

resource "random_id" "bucket_suffix" {
  count       = var.s3_bucket_name == "" ? 1 : 0
  byte_length = 8
}

# Create S3 bucket for Milvus storage
resource "aws_s3_bucket" "milvus" {
  count  = var.create_s3_bucket ? 1 : 0
  bucket = local.s3_bucket_name

  force_destroy = var.s3_bucket_force_destroy

  tags = merge(local.common_tags, {
    Name = local.s3_bucket_name
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# Block public access to the bucket
resource "aws_s3_bucket_public_access_block" "milvus" {
  count  = var.create_s3_bucket ? 1 : 0
  bucket = aws_s3_bucket.milvus[0].id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Enable versioning for data protection
resource "aws_s3_bucket_versioning" "milvus" {
  count  = var.create_s3_bucket ? 1 : 0
  bucket = aws_s3_bucket.milvus[0].id

  versioning_configuration {
    status = "Enabled"
  }
}

# Enable server-side encryption
resource "aws_s3_bucket_server_side_encryption_configuration" "milvus" {
  count  = var.create_s3_bucket ? 1 : 0
  bucket = aws_s3_bucket.milvus[0].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
    bucket_key_enabled = true
  }
}

# Configure lifecycle rules for cost optimization
resource "aws_s3_bucket_lifecycle_configuration" "milvus" {
  count  = var.create_s3_bucket ? 1 : 0
  bucket = aws_s3_bucket.milvus[0].id

  rule {
    id     = "cleanup-incomplete-uploads"
    status = "Enabled"

    # Empty filter applies to all objects in the bucket
    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  rule {
    id     = "transition-old-versions"
    status = "Enabled"

    # Empty filter applies to all objects in the bucket
    filter {}

    noncurrent_version_transition {
      noncurrent_days = 30
      storage_class   = "STANDARD_IA"
    }

    noncurrent_version_expiration {
      noncurrent_days = 90
    }
  }
}

# =============================================================================
# IAM Policy for Milvus S3 Access
# =============================================================================

resource "aws_iam_policy" "milvus_s3" {
  name        = "MilvusS3ReadWrite-${var.environment_name}"
  description = "IAM policy for Milvus to access S3 bucket"
  path        = "/"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "MilvusS3Access"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket",
          "s3:GetBucketLocation"
        ]
        Resource = [
          var.create_s3_bucket ? aws_s3_bucket.milvus[0].arn : "arn:aws:s3:::${var.s3_bucket_name}",
          var.create_s3_bucket ? "${aws_s3_bucket.milvus[0].arn}/*" : "arn:aws:s3:::${var.s3_bucket_name}/*"
        ]
      }
    ]
  })

  tags = merge(var.tags, {
    Environment = var.environment_name
    Application = "milvus"
  })
}

# =============================================================================
# IAM Role for Milvus Service Account (IRSA)
# =============================================================================

# Get OIDC provider for EKS cluster (uses ARN from SSM)
data "aws_iam_openid_connect_provider" "eks" {
  count = var.s3_use_iam_role ? 1 : 0
  arn   = local.eks_oidc_provider_arn
}

# IAM role for Milvus service account
resource "aws_iam_role" "milvus" {
  count = var.s3_use_iam_role ? 1 : 0
  name  = "milvus-s3-role-${var.environment_name}"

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
            "${local.oidc_issuer_id}:sub" = "system:serviceaccount:${var.milvus_namespace}:milvus"
            "${local.oidc_issuer_id}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = merge(var.tags, {
    Environment = var.environment_name
    Application = "milvus"
  })
}

# Attach S3 policy to the IAM role
resource "aws_iam_role_policy_attachment" "milvus_s3" {
  count      = var.s3_use_iam_role ? 1 : 0
  role       = aws_iam_role.milvus[0].name
  policy_arn = aws_iam_policy.milvus_s3.arn
}
