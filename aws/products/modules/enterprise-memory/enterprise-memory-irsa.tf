# =============================================================================
# IRSA (IAM Roles for Service Accounts) for Cognee Backend
# =============================================================================
# Creates an IAM role that Cognee backend pods (enterprise-memory-cognee
# namespace) can assume via IRSA, granting them Neptune Analytics access
# without static AWS credentials.
#
# Cognee is always part of Enterprise Memory — these resources are created
# unconditionally whenever the Enterprise Memory module is active.
#
# - An IAM role is created with an OIDC-based trust policy scoped to the
#   cognee-backend service account in the enterprise-memory-cognee namespace.
# - A Neptune Analytics IAM policy is attached to the role.
# - The role ARN is published to SSM so the application pipeline can reference
#   it when annotating the Kubernetes ServiceAccount.
#
# Prerequisites:
# - EKS cluster with OIDC provider configured (Foundation pipeline)
# - SSM parameters populated: eks/oidc_provider_arn, eks/oidc_provider_url
# =============================================================================

# -----------------------------------------------------------------------------
# SSM Parameters for OIDC (only when IRSA is enabled)
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "cognee_eks_oidc_provider_arn" {
  name = "${local.ssm_prefix}/eks/oidc_provider_arn"
}

data "aws_ssm_parameter" "cognee_eks_oidc_provider_url" {
  name = "${local.ssm_prefix}/eks/oidc_provider_url"
}

# -----------------------------------------------------------------------------
# Current AWS context (account ID)
# -----------------------------------------------------------------------------
data "aws_caller_identity" "cognee_current" {}

# -----------------------------------------------------------------------------
# IRSA Locals
# -----------------------------------------------------------------------------
locals {
  cognee_eks_oidc_provider_arn = data.aws_ssm_parameter.cognee_eks_oidc_provider_arn.value
  cognee_eks_oidc_provider_url = data.aws_ssm_parameter.cognee_eks_oidc_provider_url.value
  cognee_oidc_issuer_id        = replace(local.cognee_eks_oidc_provider_url, "https://", "")
}

# -----------------------------------------------------------------------------
# IAM Role with OIDC Trust Policy
# -----------------------------------------------------------------------------
resource "aws_iam_role" "cognee_backend" {
  name = "${var.environment_name}-cognee-backend-irsa"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = local.cognee_eks_oidc_provider_arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${local.cognee_oidc_issuer_id}:sub" = "system:serviceaccount:enterprise-memory-cognee:cognee-backend"
            "${local.cognee_oidc_issuer_id}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-cognee-backend-irsa"
  })
}


# -----------------------------------------------------------------------------
# SSM Parameter: IRSA Role ARN (for consumption by the application pipeline)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "cognee_irsa_role_arn" {
  name        = "${local.ssm_prefix}/enterprise_memory/cognee/irsa/role_arn"
  type        = "String"
  value       = aws_iam_role.cognee_backend.arn
  description = "IAM role ARN for Cognee backend IRSA — used by the application pipeline to annotate the Kubernetes ServiceAccount"

  tags = local.module_tags
}

# -----------------------------------------------------------------------------
# IAM Policy: Neptune Analytics Access
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "cognee_neptune_analytics_access" {
  statement {
    sid    = "NeptuneGraphSpecificResources"
    effect = "Allow"
    actions = [
      "neptune-graph:DeleteDataViaQuery",
      "neptune-graph:ReadDataViaQuery",
      "neptune-graph:WriteDataViaQuery",
      "neptune-graph:GetGraphSummary",
      "neptune-graph:GetGraph",
      "neptune-graph:GetQueryStatus",
    ]
    resources = ["arn:aws:neptune-graph:${var.aws_region}:*:graph/*"]
  }

  statement {
    sid    = "NeptuneGraphListActions"
    effect = "Allow"
    actions = [
      "neptune-graph:ListGraphs",
    ]
    # ListGraphs is an account-level list operation and does not support resource-level restrictions
    resources = ["*"] #checkov:skip=CKV_AWS_283:ListGraphs requires wildcard - no resource-level restriction supported
  }
}

resource "aws_iam_policy" "cognee_neptune_analytics_access" {
  name        = "${var.environment_name}-cognee-neptune-analytics-access"
  description = "Allow Cognee backend pods to read and write data in Neptune Analytics"
  policy      = data.aws_iam_policy_document.cognee_neptune_analytics_access.json

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-cognee-neptune-analytics-access"
  })
}

resource "aws_iam_role_policy_attachment" "cognee_neptune_analytics_access" {
  role       = aws_iam_role.cognee_backend.name
  policy_arn = aws_iam_policy.cognee_neptune_analytics_access.arn
}
