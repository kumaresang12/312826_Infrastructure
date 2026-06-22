# =============================================================================
# IRSA + KMS for Marketplace Pods
# =============================================================================
# Creates a KMS key and IAM role for marketplace pods to access:
# - Secrets Manager (riaimkp/${environment}/* path)
# - KMS (encrypt/decrypt for the secrets)
# - S3 (read/write to the CDN bucket)
#
# The Kubernetes ServiceAccount is NOT created here — the app pipeline creates
# it with the annotation:
#   eks.amazonaws.com/role-arn: <role ARN from SSM>
#
# ServiceAccount details:
#   Name:      secretstoremcp-sa
#   Namespace: marketplace
# =============================================================================

# -----------------------------------------------------------------------------
# Data Sources - EKS OIDC Provider
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "eks_oidc_provider_arn" {
  count = var.enable_marketplace_irsa ? 1 : 0
  name  = "${local.ssm_prefix}/eks/oidc_provider_arn"
}

data "aws_ssm_parameter" "eks_oidc_provider_url" {
  count = var.enable_marketplace_irsa ? 1 : 0
  name  = "${local.ssm_prefix}/eks/oidc_provider_url"
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  eks_oidc_provider_arn = var.enable_marketplace_irsa ? data.aws_ssm_parameter.eks_oidc_provider_arn[0].value : ""
  eks_oidc_provider_url = var.enable_marketplace_irsa ? data.aws_ssm_parameter.eks_oidc_provider_url[0].value : ""
  oidc_issuer_id        = var.enable_marketplace_irsa ? replace(local.eks_oidc_provider_url, "https://", "") : ""
}

# -----------------------------------------------------------------------------
# KMS Key for Secrets Manager encryption
# -----------------------------------------------------------------------------
resource "aws_kms_key" "marketplace_secrets" {
  count = var.enable_marketplace_irsa ? 1 : 0

  description         = "KMS key for marketplace Secrets Manager encryption in ${var.environment_name}"
  enable_key_rotation = true

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-riai-marketplace-secrets"
  })
}

resource "aws_kms_alias" "marketplace_secrets" {
  count = var.enable_marketplace_irsa ? 1 : 0

  name          = "alias/${var.environment_name}-riai-marketplace-secrets"
  target_key_id = aws_kms_key.marketplace_secrets[0].key_id
}

# -----------------------------------------------------------------------------
# IAM Role with OIDC Trust Policy
# -----------------------------------------------------------------------------
resource "aws_iam_role" "marketplace" {
  count = var.enable_marketplace_irsa ? 1 : 0

  name = "${var.environment_name}-marketplace-irsa"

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
            "${local.oidc_issuer_id}:sub" = "system:serviceaccount:${var.marketplace_namespace}:${var.marketplace_service_account_name}"
            "${local.oidc_issuer_id}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-marketplace-irsa"
  })
}

# -----------------------------------------------------------------------------
# IAM Policy: Secrets Manager + KMS + S3
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "marketplace_access" {
  count = var.enable_marketplace_irsa ? 1 : 0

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
      "arn:aws:secretsmanager:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:secret:riaimkp/${var.environment_name}/*"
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
      aws_kms_key.marketplace_secrets[0].arn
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
      "arn:aws:s3:::riai-mkp-${var.environment_name}/*"
    ]
  }

  statement {
    sid    = "S3BucketList"
    effect = "Allow"
    actions = [
      "s3:ListBucket"
    ]
    resources = [
      "arn:aws:s3:::riai-mkp-${var.environment_name}"
    ]
  }
}

resource "aws_iam_policy" "marketplace_access" {
  count = var.enable_marketplace_irsa ? 1 : 0

  name        = "${var.environment_name}-marketplace-access"
  description = "Allow marketplace pods to access Secrets Manager, KMS, and S3"
  policy      = data.aws_iam_policy_document.marketplace_access[0].json

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-marketplace-access"
  })
}

resource "aws_iam_role_policy_attachment" "marketplace_access" {
  count = var.enable_marketplace_irsa ? 1 : 0

  role       = aws_iam_role.marketplace[0].name
  policy_arn = aws_iam_policy.marketplace_access[0].arn
}

# -----------------------------------------------------------------------------
# SSM Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "marketplace_irsa_role_arn" {
  count = var.enable_marketplace_irsa ? 1 : 0

  name        = "${local.ssm_prefix}/marketplace/irsa/role_arn"
  type        = "String"
  value       = aws_iam_role.marketplace[0].arn
  description = "IAM role ARN for marketplace IRSA — annotate ServiceAccount ${var.marketplace_service_account_name} in namespace ${var.marketplace_namespace}"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "marketplace_kms_key_arn" {
  count = var.enable_marketplace_irsa ? 1 : 0

  name        = "${local.ssm_prefix}/marketplace/kms/key_arn"
  type        = "String"
  value       = aws_kms_key.marketplace_secrets[0].arn
  description = "KMS key ARN for marketplace Secrets Manager encryption"

  tags = local.module_tags
}
