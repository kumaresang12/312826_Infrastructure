# =============================================================================
# S3 Bucket for Marketplace
# =============================================================================
# One bucket per environment: riai-mkp-<environment_name>
# Used by marketplace pods for object storage (GetObject, PutObject).
# The IRSA policy in marketplace-irsa.tf already grants access to this bucket.
# =============================================================================

locals {
  marketplace_bucket_name = "riai-mkp-${var.environment_name}"
}

# -----------------------------------------------------------------------------
# S3 Bucket
# -----------------------------------------------------------------------------

resource "aws_s3_bucket" "marketplace" {
  bucket = local.marketplace_bucket_name

  tags = merge(local.module_tags, {
    Name        = local.marketplace_bucket_name
    Description = "Marketplace object storage"
  })
}

resource "aws_s3_bucket_versioning" "marketplace" {
  bucket = aws_s3_bucket.marketplace.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "marketplace" {
  bucket = aws_s3_bucket.marketplace.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "marketplace" {
  bucket = aws_s3_bucket.marketplace.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# -----------------------------------------------------------------------------
# NOTE: Bucket policy is defined in marketplace-cdn.tf (combines OAC + SSL-only)
# -----------------------------------------------------------------------------

# -----------------------------------------------------------------------------
# SSM Output: Bucket name for downstream consumers
# -----------------------------------------------------------------------------

resource "aws_ssm_parameter" "marketplace_bucket_name" {
  name        = "${local.ssm_prefix}/marketplace/s3/bucket_name"
  type        = "String"
  value       = aws_s3_bucket.marketplace.bucket
  description = "S3 bucket name for Marketplace object storage"

  tags = local.module_tags
}
