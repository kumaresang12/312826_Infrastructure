# =============================================================================
# S3 Bucket + IRSA for SecGov / Evidence API
# =============================================================================
# Creates an S3 bucket for Evidence API file storage and an IAM role (IRSA)
# that allows EKS pods to access the bucket with least-privilege permissions.
#
# Pattern reference: aws/opa/opa-s3.tf
# =============================================================================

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
  #checkov:skip=CKV_AWS_144: Cross-region replication not required for this workload; DR strategy uses versioning and lifecycle rules
  #checkov:skip=CKV_AWS_193: S3 event notifications are out-of-scope for this module; events are handled at application layer
  bucket        = local.bucket_name
  force_destroy = var.force_destroy

  tags = merge(var.tags, {
    Purpose = "Evidence API file storage"
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# Enable versioning
resource "aws_s3_bucket_versioning" "evidence" {
  bucket = aws_s3_bucket.evidence.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Server-side encryption (SSE-KMS using AWS managed key aws/s3 by default)
resource "aws_s3_bucket_server_side_encryption_configuration" "evidence" {
  bucket = aws_s3_bucket.evidence.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = var.kms_key_arn != "" ? var.kms_key_arn : null
    }
    bucket_key_enabled = true
  }
}

# Access logging
# checkov:skip=CKV_AWS_18: Logging bucket is provided via variable; skipped when not configured to avoid circular dependency
resource "aws_s3_bucket_logging" "evidence" {
  count = var.access_logging_bucket != "" ? 1 : 0

  bucket        = aws_s3_bucket.evidence.id
  target_bucket = var.access_logging_bucket
  target_prefix = "s3-access-logs/${local.bucket_name}/"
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

    # Apply this lifecycle rule to all objects in the bucket.
    filter {}

    noncurrent_version_transition {
      noncurrent_days = var.noncurrent_transition_days
      storage_class   = "STANDARD_IA"
    }

    noncurrent_version_expiration {
      noncurrent_days = var.noncurrent_expiration_days
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = var.abort_incomplete_upload_days
    }
  }
}

# =============================================================================
# Kubernetes Namespace
# =============================================================================

resource "kubernetes_namespace" "secgov" {
  count = var.create_namespace ? 1 : 0

  metadata {
    name = var.secgov_namespace

    labels = {
      name        = var.secgov_namespace
      environment = var.environment_name
      managed-by  = "terraform"
    }
  }
}

# =============================================================================
# Kubernetes ServiceAccount — with IRSA annotation
# =============================================================================
# The ServiceAccount is created here (following the OPA pattern) so that the
# eks.amazonaws.com/role-arn annotation is set at provision time, enabling
# IRSA token injection for EKS pods running as this ServiceAccount.
# =============================================================================

resource "kubernetes_service_account" "evidence_api_sa" {
  metadata {
    name      = var.service_account_name
    namespace = var.secgov_namespace
    annotations = {
      "eks.amazonaws.com/role-arn" = aws_iam_role.irsa.arn
    }
  }

  depends_on = [
    kubernetes_namespace.secgov,
    aws_iam_role_policy_attachment.evidence_s3_access,
  ]
}

# =============================================================================
# IRSA Role — allows EKS Evidence API pods to access S3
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

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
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

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# Attach policy to IRSA role
resource "aws_iam_role_policy_attachment" "evidence_s3_access" {
  role       = aws_iam_role.irsa.name
  policy_arn = aws_iam_policy.evidence_s3_access.arn
}