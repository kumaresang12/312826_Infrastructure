# =============================================================================
# IRSA + KMS for Talent Acquisition Pods
# =============================================================================
# Creates a KMS key and IAM role for talent-acquisition pods to access:
# - Secrets Manager (riaita/${environment}/* path)
# - KMS (encrypt/decrypt for the secrets)
# - S3 (read/write to the talent-acquisition bucket)
#
# The Kubernetes ServiceAccount is NOT created here — the app pipeline creates
# it with the annotation:
#   eks.amazonaws.com/role-arn: <role ARN from SSM>
#
# ServiceAccount details:
#   Name:      sa
#   Namespace: talent-acquisition
# =============================================================================

# -----------------------------------------------------------------------------
# Data Sources - EKS OIDC Provider
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "eks_oidc_provider_arn" {
  name = "${local.ssm_prefix}/eks/oidc_provider_arn"
}

data "aws_ssm_parameter" "eks_oidc_provider_url" {
  name = "${local.ssm_prefix}/eks/oidc_provider_url"
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  eks_oidc_provider_arn = data.aws_ssm_parameter.eks_oidc_provider_arn.value
  eks_oidc_provider_url = data.aws_ssm_parameter.eks_oidc_provider_url.value
  oidc_issuer_id        = replace(local.eks_oidc_provider_url, "https://", "")
}

# -----------------------------------------------------------------------------
# KMS Key for Secrets Manager encryption
# -----------------------------------------------------------------------------
resource "aws_kms_key" "talent_acquisition_secrets" {
  description         = "KMS key for talent-acquisition Secrets Manager encryption in ${var.environment_name}"
  enable_key_rotation = true

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-talent-acquisition-secrets"
  })
}

resource "aws_kms_alias" "talent_acquisition_secrets" {
  name          = "alias/${var.environment_name}-riai-talent-acquisition-secrets"
  target_key_id = aws_kms_key.talent_acquisition_secrets.key_id
}

# -----------------------------------------------------------------------------
# IAM Role with OIDC Trust Policy
# -----------------------------------------------------------------------------
resource "aws_iam_role" "talent_acquisition" {
  name = "${var.environment_name}-talent-acquisition-irsa"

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
            "${local.oidc_issuer_id}:sub" = "system:serviceaccount:${var.talent_acquisition_namespace}:${var.talent_acquisition_service_account_name}"
            "${local.oidc_issuer_id}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-talent-acquisition-irsa"
  })
}

# -----------------------------------------------------------------------------
# IAM Policy: Secrets Manager + KMS + S3
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "talent_acquisition_access" {
  statement {
    sid    = "SecretsManagerAccess"
    effect = "Allow"
    actions = [
      "secretsmanager:GetSecretValue",
      "secretsmanager:DescribeSecret",
      "secretsmanager:CreateSecret",
      "secretsmanager:PutSecretValue",
      "secretsmanager:UpdateSecret"
    ]
    resources = [
      "arn:aws:secretsmanager:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:secret:riaita/${var.environment_name}/*"
    ]
  }

  statement {
    sid    = "KMSAccess"
    effect = "Allow"
    actions = [
      "kms:Decrypt",
      "kms:Encrypt",
      "kms:GenerateDataKey",
      "kms:DescribeKey"
    ]
    resources = [
      aws_kms_key.talent_acquisition_secrets.arn
    ]
  }

  statement {
    sid    = "S3BucketAccess"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject"
    ]
    resources = [
      "arn:aws:s3:::riai-ta-${var.environment_name}/*"
    ]
  }

  statement {
    sid    = "S3AttachmentsDelete"
    effect = "Allow"
    actions = [
      "s3:DeleteObject"
    ]
    resources = [
      "arn:aws:s3:::riai-ta-${var.environment_name}/attachments/*"
    ]
  }

  statement {
    sid    = "S3BucketList"
    effect = "Allow"
    actions = [
      "s3:ListBucket"
    ]
    resources = [
      "arn:aws:s3:::riai-ta-${var.environment_name}"
    ]
  }
}

resource "aws_iam_policy" "talent_acquisition_access" {
  name        = "${var.environment_name}-talent-acquisition-access"
  description = "Allow talent-acquisition pods to access Secrets Manager, KMS, and S3"
  policy      = data.aws_iam_policy_document.talent_acquisition_access.json

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-talent-acquisition-access"
  })
}

resource "aws_iam_role_policy_attachment" "talent_acquisition_access" {
  role       = aws_iam_role.talent_acquisition.name
  policy_arn = aws_iam_policy.talent_acquisition_access.arn
}

# -----------------------------------------------------------------------------
# SSM Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "talent_acquisition_irsa_role_arn" {
  name        = "${local.ssm_prefix}/talent-acquisition/irsa/role_arn"
  type        = "String"
  value       = aws_iam_role.talent_acquisition.arn
  description = "IAM role ARN for talent-acquisition IRSA — annotate ServiceAccount ${var.talent_acquisition_service_account_name} in namespace ${var.talent_acquisition_namespace}"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "talent_acquisition_kms_key_arn" {
  name        = "${local.ssm_prefix}/talent-acquisition/kms/key_arn"
  type        = "String"
  value       = aws_kms_key.talent_acquisition_secrets.arn
  description = "KMS key ARN for talent-acquisition Secrets Manager encryption"

  tags = local.module_tags
}
