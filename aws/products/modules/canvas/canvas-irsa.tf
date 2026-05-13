# =============================================================================
# IRSA (IAM Roles for Service Accounts) for Canvas Backend
# =============================================================================
# Creates an IAM role that Canvas backend pods can assume via IRSA.
# The Kubernetes ServiceAccount is created and annotated in the application
# pipeline — not here — to keep infrastructure and deployment concerns separate.
#
# When IRSA is enabled:
# - An IAM role is created with an OIDC-based trust policy scoped to the
#   Canvas backend service account in the target namespace.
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
data "aws_ssm_parameter" "eks_oidc_provider_arn" {
  count = var.enable_irsa ? 1 : 0
  name  = "${local.ssm_prefix}/eks/oidc_provider_arn"
}

data "aws_ssm_parameter" "eks_oidc_provider_url" {
  count = var.enable_irsa ? 1 : 0
  name  = "${local.ssm_prefix}/eks/oidc_provider_url"
}

# -----------------------------------------------------------------------------
# Current AWS context (account ID and region)
# -----------------------------------------------------------------------------
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# -----------------------------------------------------------------------------
# IRSA Locals
# -----------------------------------------------------------------------------
locals {
  eks_oidc_provider_arn = var.enable_irsa ? data.aws_ssm_parameter.eks_oidc_provider_arn[0].value : ""
  eks_oidc_provider_url = var.enable_irsa ? data.aws_ssm_parameter.eks_oidc_provider_url[0].value : ""
  oidc_issuer_id        = var.enable_irsa ? replace(local.eks_oidc_provider_url, "https://", "") : ""
}

# -----------------------------------------------------------------------------
# IAM Role with OIDC Trust Policy
# -----------------------------------------------------------------------------
resource "aws_iam_role" "canvas_backend" {
  count = var.enable_irsa ? 1 : 0

  name = "${var.environment_name}-canvas-backend-irsa"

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
            "${local.oidc_issuer_id}:sub" = "system:serviceaccount:${var.canvas_namespace}:${var.canvas_service_account_name}"
            "${local.oidc_issuer_id}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-canvas-backend-irsa"
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# -----------------------------------------------------------------------------
# SSM Parameter: IRSA Role ARN (for consumption by the application pipeline)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "canvas_irsa_role_arn" {
  count = var.enable_irsa ? 1 : 0

  name        = "${local.ssm_prefix}/canvas/irsa/role_arn"
  type        = "String"
  value       = aws_iam_role.canvas_backend[0].arn
  description = "IAM role ARN for Canvas backend IRSA — used by the application pipeline to annotate the Kubernetes ServiceAccount"

  tags = local.module_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# -----------------------------------------------------------------------------
# IAM Policy: Bedrock Agent Access
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "canvas_agent_access" {
  count = var.enable_irsa ? 1 : 0

  statement {
    sid    = "AgentAccess"
    effect = "Allow"
    actions = [
      "bedrock:InvokeAgent",
      "bedrock:Retrieve",
      "bedrock:RetrieveAndGenerate"
    ]
    resources = [
      "*"
    ]
  }
}

resource "aws_iam_policy" "canvas_agent_access" {
  count = var.enable_irsa ? 1 : 0

  name        = "${var.environment_name}-canvas-agent-access"
  description = "Allow Canvas backend pods to invoke Bedrock agents and retrieve from knowledge bases"
  policy      = data.aws_iam_policy_document.canvas_agent_access[0].json

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-canvas-agent-access"
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_iam_role_policy_attachment" "canvas_agent_access" {
  count = var.enable_irsa ? 1 : 0

  role       = aws_iam_role.canvas_backend[0].name
  policy_arn = aws_iam_policy.canvas_agent_access[0].arn
}

# -----------------------------------------------------------------------------
# IAM Policy: Bedrock Agent Creation
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "canvas_agent_creation" {
  count = var.enable_irsa ? 1 : 0

  statement {
    sid    = "BedrockAgentActions"
    effect = "Allow"
    actions = [
      "bedrock:CreateAgent",
      "bedrock:PrepareAgent",
      "bedrock:GetAgent",
      "bedrock:CreateAgentAlias",
      "bedrock:InvokeAgent"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "BedrockCreateServiceLinkedRole"
    effect = "Allow"
    actions = ["iam:CreateServiceLinkedRole"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "iam:AWSServiceName"
      values   = ["bedrock.amazonaws.com"]
    }
  }

  statement {
    sid    = "BedrockPassRole"
    effect = "Allow"
    actions = ["iam:PassRole"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["bedrock.amazonaws.com"]
    }
  }

  statement {
    sid    = "BedrockRoleManagement"
    effect = "Allow"
    actions = [
      "iam:CreateRole",
      "iam:PutRolePolicy"
    ]
    resources = [
      "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/CommonRuntime_*"
    ]
  }
}

resource "aws_iam_policy" "canvas_agent_creation" {
  count = var.enable_irsa ? 1 : 0

  name        = "${var.environment_name}-canvas-agent-creation"
  description = "Allow Canvas backend pods to create and manage Bedrock agents"
  policy      = data.aws_iam_policy_document.canvas_agent_creation[0].json

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-canvas-agent-creation"
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_iam_role_policy_attachment" "canvas_agent_creation" {
  count = var.enable_irsa ? 1 : 0

  role       = aws_iam_role.canvas_backend[0].name
  policy_arn = aws_iam_policy.canvas_agent_creation[0].arn
}

# -----------------------------------------------------------------------------
# IAM Policy: Bedrock Agent Deployment
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "canvas_agent_deployment" {
  count = var.enable_irsa ? 1 : 0

  statement {
    effect = "Allow"
    actions = [
      "bedrock:InvokeModel",
      "bedrock:InvokeModelWithResponseStream"
    ]
    resources = ["*"]
  }

  statement {
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
      "s3:DeleteObject",
      "s3:ListBucket"
    ]
    resources = [
      "arn:aws:s3:::${local.builder_agent_artifacts_bucket}",
      "arn:aws:s3:::${local.builder_agent_artifacts_bucket}/*"
    ]
  }

  statement {
    effect = "Allow"
    actions = [
      "lambda:CreateFunction",
      "lambda:UpdateFunctionCode",
      "lambda:UpdateFunctionConfiguration",
      "lambda:GetFunction",
      "lambda:GetFunctionConfiguration",
      "lambda:GetFunctionUrlConfig",
      "lambda:CreateFunctionUrlConfig",
      "lambda:PublishVersion",
      "lambda:ListVersionsByFunction",
      "lambda:GetFunctionUrlConfig",
      "lambda:CreateFunctionUrlConfig",
      "lambda:UpdateFunctionUrlConfig",
      "lambda:DeleteFunctionUrlConfig",
      "lambda:AddPermission",
      "lambda:RemovePermission",
      "lambda:GetPolicy",
      "lambda:DeleteFunction"
    ]
    resources = ["*"]
  }

  statement {
    effect = "Allow"
    actions = [
      "ecr:DescribeRepositories",
      "ecr:CreateRepository",
      "ecr:GetAuthorizationToken",
      "ecr:PutImage",
      "ecr:BatchUploadLayerPart",
      "ecr:BatchCheckLayerAvailability",
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchGetImage",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:TagResource",
      "ecr:PutLifecyclePolicy",
      "ecr:DescribeImages",
      "ecr:ListImages",
      "codebuild:StartBuild",
      "codebuild:BatchGetBuilds"
   ]
    resources = ["*"]
  }

  statement {
    effect = "Allow"
    actions = [
      "iam:GetRole",
      "iam:CreateRole",
      "iam:AttachRolePolicy",
      "iam:PutRolePolicy",
      "iam:PassRole"
    ]
    resources = [
      "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/lambdaExecutionRole"
    ]
  }

  statement {
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogGroups"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "canvas_agent_deployment" {
  count = var.enable_irsa ? 1 : 0

  name        = "${var.environment_name}-canvas-agent-deployment"
  description = "Allow Canvas backend pods to deploy Bedrock agents (invoke models, manage Lambda functions and IAM roles)"
  policy      = data.aws_iam_policy_document.canvas_agent_deployment[0].json

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-canvas-agent-deployment"
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_iam_role_policy_attachment" "canvas_agent_deployment" {
  count = var.enable_irsa ? 1 : 0

  role       = aws_iam_role.canvas_backend[0].name
  policy_arn = aws_iam_policy.canvas_agent_deployment[0].arn
}

# -----------------------------------------------------------------------------
# AWS Managed Policy Attachments
# -----------------------------------------------------------------------------
resource "aws_iam_role_policy_attachment" "canvas_bedrock_limited_access" {
  count = var.enable_irsa ? 1 : 0

  role       = aws_iam_role.canvas_backend[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonBedrockLimitedAccess"
}

resource "aws_iam_role_policy_attachment" "canvas_secrets_manager_read_only" {
  count = var.enable_irsa ? 1 : 0

  role       = aws_iam_role.canvas_backend[0].name
  policy_arn = "arn:aws:iam::aws:policy/AWSSecretsManagerClientReadOnlyAccess"
}
