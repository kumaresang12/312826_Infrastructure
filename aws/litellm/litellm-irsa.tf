# =============================================================================
# IRSA (IAM Roles for Service Accounts) for LiteLLM
# =============================================================================
# Enables LiteLLM pods to assume an IAM role for:
# - AWS Bedrock model invocation (no API keys needed)
# - AWS Secrets Manager read access (optional, for runtime secret retrieval)
#
# When IRSA is enabled:
# - A Kubernetes ServiceAccount is created with the IAM role annotation
# - The Helm chart is configured to use this ServiceAccount (not create its own)
# - The pod automatically receives temporary AWS credentials via IRSA
#
# Prerequisites:
# - EKS cluster with OIDC provider configured (Foundation pipeline)
# - SSM parameters populated: eks/oidc_provider_arn, eks/oidc_provider_url
# =============================================================================

# -----------------------------------------------------------------------------
# SSM Parameters for OIDC (only when IRSA is enabled)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "eks_oidc_provider_arn" {
  count = var.enable_irsa ? 1 : 0
  name  = "${local.ssm_prefix}/eks/oidc_provider_arn"
}

data "aws_ssm_parameter" "eks_oidc_provider_url" {
  count = var.enable_irsa ? 1 : 0
  name  = "${local.ssm_prefix}/eks/oidc_provider_url"
}

# -----------------------------------------------------------------------------
# IRSA Locals
# -----------------------------------------------------------------------------
locals {
  eks_oidc_provider_arn = var.enable_irsa ? data.aws_ssm_parameter.eks_oidc_provider_arn[0].value : ""
  eks_oidc_provider_url = var.enable_irsa ? data.aws_ssm_parameter.eks_oidc_provider_url[0].value : ""
  oidc_issuer_id        = var.enable_irsa ? replace(local.eks_oidc_provider_url, "https://", "") : ""

  # Resolve the service account name for IRSA
  litellm_sa_name = var.enable_irsa ? (
    var.litellm_service_account_name != "" ? var.litellm_service_account_name : "litellm"
  ) : var.litellm_service_account_name
}

# -----------------------------------------------------------------------------
# IAM Policy: Bedrock Access
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "litellm_bedrock" {
  count = var.enable_irsa && var.enable_bedrock ? 1 : 0

  statement {
    sid    = "BedrockInvoke"
    effect = "Allow"
    actions = [
      "bedrock:InvokeModel",
      "bedrock:InvokeModelWithResponseStream",
      "bedrock:ListFoundationModels",
      "bedrock:GetFoundationModel"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "litellm_bedrock" {
  count = var.enable_irsa && var.enable_bedrock ? 1 : 0

  name        = "${var.environment_name}-litellm-bedrock"
  description = "Allow LiteLLM pods to invoke AWS Bedrock models"
  policy      = data.aws_iam_policy_document.litellm_bedrock[0].json

  tags = merge(local.common_tags, {
    Name = "${var.environment_name}-litellm-bedrock"
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# -----------------------------------------------------------------------------
# IAM Policy: Secrets Manager Read Access
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "litellm_secrets" {
  count = var.enable_irsa && length(var.litellm_model_secrets) > 0 ? 1 : 0

  statement {
    sid    = "SecretsManagerRead"
    effect = "Allow"
    actions = [
      "secretsmanager:GetSecretValue",
      "secretsmanager:DescribeSecret"
    ]
    resources = [
      for env_var, secret_config in var.litellm_model_secrets :
      "arn:aws:secretsmanager:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:secret:${secret_config.secret_name}-*"
    ]
  }
}

resource "aws_iam_policy" "litellm_secrets" {
  count = var.enable_irsa && length(var.litellm_model_secrets) > 0 ? 1 : 0

  name        = "${var.environment_name}-litellm-secrets"
  description = "Allow LiteLLM pods to read API keys from Secrets Manager"
  policy      = data.aws_iam_policy_document.litellm_secrets[0].json

  tags = merge(local.common_tags, {
    Name = "${var.environment_name}-litellm-secrets"
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# -----------------------------------------------------------------------------
# IAM Role with OIDC Trust Policy
# -----------------------------------------------------------------------------
resource "aws_iam_role" "litellm" {
  count = var.enable_irsa ? 1 : 0

  name = "${var.environment_name}-litellm-irsa"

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
            "${local.oidc_issuer_id}:sub" = "system:serviceaccount:${var.litellm_namespace}:${local.litellm_sa_name}"
            "${local.oidc_issuer_id}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = merge(local.common_tags, {
    Name = "${var.environment_name}-litellm-irsa"
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# Attach Bedrock policy
resource "aws_iam_role_policy_attachment" "litellm_bedrock" {
  count = var.enable_irsa && var.enable_bedrock ? 1 : 0

  role       = aws_iam_role.litellm[0].name
  policy_arn = aws_iam_policy.litellm_bedrock[0].arn
}

# Attach Secrets Manager policy
resource "aws_iam_role_policy_attachment" "litellm_secrets" {
  count = var.enable_irsa && length(var.litellm_model_secrets) > 0 ? 1 : 0

  role       = aws_iam_role.litellm[0].name
  policy_arn = aws_iam_policy.litellm_secrets[0].arn
}

# -----------------------------------------------------------------------------
# Kubernetes Service Account with IRSA Annotation
# -----------------------------------------------------------------------------
resource "kubernetes_service_account" "litellm" {
  count = var.enable_irsa ? 1 : 0

  metadata {
    name      = local.litellm_sa_name
    namespace = var.litellm_namespace

    annotations = {
      "eks.amazonaws.com/role-arn" = aws_iam_role.litellm[0].arn
    }

    labels = {
      "app.kubernetes.io/name"       = "litellm"
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }

  depends_on = [kubernetes_namespace.litellm]
}
