# =============================================================================
# S3 Bucket for Talent Acquisition
# =============================================================================
# One bucket per environment: riai-<environment_name>-ta-bucket
# Used by talent-acquisition pods for object storage (GetObject, PutObject).
# The IRSA policy in talent-acquisition-irsa.tf already grants access to this bucket.
# =============================================================================

locals {
  talent_acquisition_bucket_name = "riai-${var.environment_name}-talentacquisition"
}

# -----------------------------------------------------------------------------
# S3 Bucket
# -----------------------------------------------------------------------------

resource "aws_s3_bucket" "talent_acquisition" {
  bucket = local.talent_acquisition_bucket_name

  tags = merge(local.module_tags, {
    Name        = local.talent_acquisition_bucket_name
    Description = "Talent Acquisition object storage"
  })
}

resource "aws_s3_bucket_versioning" "talent_acquisition" {
  bucket = aws_s3_bucket.talent_acquisition.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "talent_acquisition" {
  bucket = aws_s3_bucket.talent_acquisition.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "talent_acquisition" {
  bucket = aws_s3_bucket.talent_acquisition.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# -----------------------------------------------------------------------------
# CORS Configuration
# -----------------------------------------------------------------------------

resource "aws_s3_bucket_cors_configuration" "talent_acquisition" {
  bucket = aws_s3_bucket.talent_acquisition.id

  cors_rule {
    allowed_headers = [
      "Content-Type",
      "Content-Length",
      "x-amz-server-side-encryption",
      "x-amz-meta-attachment-id",
      "x-amz-meta-session-id",
      "x-amz-meta-uploader"
    ]
    allowed_methods = ["PUT", "GET", "HEAD"]
    allowed_origins = [var.environment_base_url]
    expose_headers  = ["ETag"]
    max_age_seconds = 3000
  }
}

# -----------------------------------------------------------------------------
# Lifecycle Configuration
# -----------------------------------------------------------------------------

resource "aws_s3_bucket_lifecycle_configuration" "talent_acquisition" {
  bucket = aws_s3_bucket.talent_acquisition.id

  rule {
    id     = "expire_attachments"
    status = "Enabled"

    filter {
      prefix = "attachments/"
    }

    expiration {
      days = 35
    }

    noncurrent_version_expiration {
      noncurrent_days = 1
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 2
    }
  }

  rule {
    id     = "cleanup_expired_delete_markers"
    status = "Enabled"

    filter {
      prefix = "attachments/"
    }

    expiration {
      expired_object_delete_marker = true
    }
  }
}

# -----------------------------------------------------------------------------
# SSM Output: Bucket name for downstream consumers
# -----------------------------------------------------------------------------

resource "aws_ssm_parameter" "talent_acquisition_bucket_name" {
  name        = "${local.ssm_prefix}/talent-acquisition/s3/bucket_name"
  type        = "String"
  value       = aws_s3_bucket.talent_acquisition.bucket
  description = "S3 bucket name for Talent Acquisition object storage"

  tags = local.module_tags
}
