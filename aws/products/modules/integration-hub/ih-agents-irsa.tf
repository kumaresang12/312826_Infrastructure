# =============================================================================
# IRSA + S3 Bucket for IH-Agent Code Analyser
# =============================================================================
# Creates an S3 bucket and IAM role for the code-analyser service running in
# the ih-agent namespace. The Kubernetes ServiceAccount is NOT created here —
# it must be created by the application pipeline with the annotation:
#   eks.amazonaws.com/role-arn: <role ARN from SSM>
#
# ServiceAccount details:
#   Name:      ih-agent-s3
#   Namespace: ih-agent
#
# The role ARN is published to SSM for the app pipeline to consume.
# =============================================================================

# -----------------------------------------------------------------------------
# S3 Bucket
# -----------------------------------------------------------------------------
resource "aws_s3_bucket" "code_analyser" {
  bucket = "${var.environment_name}-code-analyser-bucket"

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-code-analyser-bucket"
  })
}

resource "aws_s3_bucket_versioning" "code_analyser" {
  bucket = aws_s3_bucket.code_analyser.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "code_analyser" {
  bucket = aws_s3_bucket.code_analyser.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "code_analyser" {
  bucket = aws_s3_bucket.code_analyser.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# -----------------------------------------------------------------------------
# IAM Policy: S3 Access
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "code_analyser_s3" {
  statement {
    sid    = "CodeAnalyserS3ReadWrite"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject"
    ]
    resources = [
      "${aws_s3_bucket.code_analyser.arn}/*"
    ]
  }

  statement {
    sid    = "CodeAnalyserS3List"
    effect = "Allow"
    actions = [
      "s3:ListBucket"
    ]
    resources = [
      aws_s3_bucket.code_analyser.arn
    ]
  }
}

resource "aws_iam_policy" "code_analyser_s3" {
  name        = "${var.environment_name}-code-analyser-s3-access"
  description = "Allow ih-agent code-analyser pods to read/write to the code-analyser bucket"
  policy      = data.aws_iam_policy_document.code_analyser_s3.json

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-code-analyser-s3-access"
  })
}

# -----------------------------------------------------------------------------
# IAM Role with OIDC Trust Policy
# -----------------------------------------------------------------------------
resource "aws_iam_role" "code_analyser" {
  name = "${var.environment_name}-code-analyser-irsa"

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
            "${local.oidc_issuer_id}:sub" = "system:serviceaccount:ih-agent:ih-agent-s3"
            "${local.oidc_issuer_id}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-code-analyser-irsa"
  })
}

resource "aws_iam_role_policy_attachment" "code_analyser_s3" {
  role       = aws_iam_role.code_analyser.name
  policy_arn = aws_iam_policy.code_analyser_s3.arn
}

# -----------------------------------------------------------------------------
# SSM Parameter: Role ARN (for app pipeline to annotate ServiceAccount)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "code_analyser_irsa_role_arn" {
  name        = "${local.ssm_prefix}/ih_agent/code_analyser/irsa/role_arn"
  type        = "String"
  value       = aws_iam_role.code_analyser.arn
  description = "IAM role ARN for ih-agent code-analyser IRSA — annotate ServiceAccount ih-agent-s3 in namespace ih-agent with this value"

  tags = local.module_tags
}
