# =============================================================================
# S3 Bucket + IRSA for SecGov / Evidence API
# =============================================================================
# Creates an S3 bucket for Evidence API file storage and an IAM role (IRSA)
# that allows EKS pods to access the bucket with least-privilege permissions.
#
# Pattern reference: aws/opa/opa-s3.tf
# =============================================================================

data "aws_caller_identity" "current" {}

# =============================================================================
# OIDC Configuration for IRSA
# =============================================================================

locals {
  bucket_name = "${lower(var.client_id)}-${var.environment_name}-secgov-evidence"
  # Extract OIDC issuer ID from the URL for IAM role trust policy
  oidc_issuer_id = replace(var.eks_oidc_provider_url, "https://", "")
}

# =============================================================================
# S3 Bucket
# =============================================================================

resource "aws_s3_bucket" "evidence" {
  bucket = local.bucket_name

  tags = merge(var.tags, {
    Purpose = "Evidence API file storage"
  })
}

# Enable versioning
resource "aws_s3_bucket_versioning" "evidence" {
  bucket = aws_s3_bucket.evidence.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Server-side encryption (AES-256)
resource "aws_s3_bucket_server_side_encryption_configuration" "evidence" {
  bucket = aws_s3_bucket.evidence.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
    bucket_key_enabled = true
  }
}

# Block all public access
resource "aws_s3_bucket_public_access_block" "evidence" {
  bucket = aws_s3_bucket.evidence.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Lifecycle rules: transition old versions to STANDARD_IA, then expire
resource "aws_s3_bucket_lifecycle_configuration" "evidence" {
  bucket = aws_s3_bucket.evidence.id

  rule {
    id     = "noncurrent-version-management"
    status = "Enabled"

    noncurrent_version_transition {
      noncurrent_days = var.noncurrent_transition_days
      storage_class   = "STANDARD_IA"
    }

    noncurrent_version_expiration {
      noncurrent_days = var.noncurrent_expiration_days
    }
  }
}

# =============================================================================
# IRSA Role — allows EKS Evidence API pods to access S3
# =============================================================================
# NOTE: The Kubernetes ServiceAccount is NOT created here.
# It will be created in the application repo's K8s manifests,
# with the eks.amazonaws.com/role-arn annotation pointing to this role.
# =============================================================================

resource "aws_iam_role" "irsa" {
  name = "${lower(var.client_id)}-${var.environment_name}-secgov-evidence-s3"

  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Principal = {
          Federated = var.eks_oidc_provider_arn
        },
        Action = "sts:AssumeRoleWithWebIdentity",
        Condition = {
          StringEquals = {
            "${local.oidc_issuer_id}:sub" = "system:serviceaccount:${var.secgov_namespace}:${var.service_account_name}",
            "${local.oidc_issuer_id}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = var.tags
}

# =============================================================================
# IAM Policy — least-privilege S3 access for Evidence API
# =============================================================================

data "aws_iam_policy_document" "evidence_s3_access" {
  statement {
    sid     = "ListBucket"
    effect  = "Allow"
    actions = ["s3:ListBucket"]

    resources = [
      aws_s3_bucket.evidence.arn
    ]
  }

  statement {
    sid    = "ObjectAccess"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
    ]

    resources = [
      "${aws_s3_bucket.evidence.arn}/*"
    ]
  }
}

resource "aws_iam_policy" "evidence_s3_access" {
  name        = "${lower(var.client_id)}-${var.environment_name}-secgov-evidence-s3-access"
  description = "Least-privilege S3 access for Evidence API on ${aws_s3_bucket.evidence.bucket}"

  policy = data.aws_iam_policy_document.evidence_s3_access.json

  tags = var.tags
}

# Attach policy to IRSA role
resource "aws_iam_role_policy_attachment" "evidence_s3_access" {
  role       = aws_iam_role.irsa.name
  policy_arn = aws_iam_policy.evidence_s3_access.arn
}