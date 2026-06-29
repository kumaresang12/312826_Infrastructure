# =============================================================================
# Construct ASL — Build Infrastructure
# =============================================================================
# Creates the AWS-side infrastructure to support in-cluster container image
# builds for Construct ASL agent services. Build jobs are ephemeral Kubernetes
# pods; this module provides the IAM identity (IRSA) they need to read build
# contexts from S3 and push images to ECR.
#
# The corresponding K8s resources (namespace, ServiceAccount annotation, RBAC,
# NetworkPolicy) are managed by the construct-asl application manifests
# (see build-service/k8s/).
# =============================================================================

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

locals {
  ssm_prefix = "/${var.environment_name}/riai"

  eks_oidc_provider_arn = data.aws_ssm_parameter.eks_oidc_provider_arn.value
  eks_oidc_provider_url = data.aws_ssm_parameter.eks_oidc_provider_url.value
  oidc_issuer_id        = replace(local.eks_oidc_provider_url, "https://", "")

  s3_bucket_name = var.s3_bucket_name != "" ? var.s3_bucket_name : "riai-${var.environment_name}-vscode-uploads"

  module_tags = merge(var.tags, {
    Application = "construct-asl"
  })
}

data "aws_caller_identity" "current" {}

data "aws_ssm_parameter" "eks_oidc_provider_arn" {
  name = "${local.ssm_prefix}/eks/oidc_provider_arn"
}

data "aws_ssm_parameter" "eks_oidc_provider_url" {
  name = "${local.ssm_prefix}/eks/oidc_provider_url"
}

# =============================================================================
# IRSA — IAM Role for build job pods
# =============================================================================

resource "aws_iam_role" "build" {
  name = "${var.environment_name}-construct-asl-build-irsa"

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
            "${local.oidc_issuer_id}:sub" = "system:serviceaccount:${var.namespace}:${var.service_account_name}"
            "${local.oidc_issuer_id}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-construct-asl-build-irsa"
  })
}

data "aws_iam_policy_document" "build" {
  statement {
    sid       = "ECRAuthToken"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid    = "ECRPush"
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchGetImage",
    ]
    resources = [
      "arn:aws:ecr:${var.aws_region}:${data.aws_caller_identity.current.account_id}:repository/${var.ecr_repo_name}"
    ]
  }

  statement {
    sid    = "S3BuildContext"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:HeadObject",
    ]
    resources = ["arn:aws:s3:::${local.s3_bucket_name}/*"]
  }
}

resource "aws_iam_policy" "build" {
  name        = "${var.environment_name}-construct-asl-build-policy"
  description = "Allows construct-asl build job pods to read S3 build contexts and push to ECR"
  policy      = data.aws_iam_policy_document.build.json
  tags        = local.module_tags
}

resource "aws_iam_role_policy_attachment" "build" {
  role       = aws_iam_role.build.name
  policy_arn = aws_iam_policy.build.arn
}

# =============================================================================
# SSM Parameters — consumed by construct-asl application manifests (build-service/k8s/)
# =============================================================================

resource "aws_ssm_parameter" "build_irsa_role_arn" {
  name        = "${local.ssm_prefix}/construct-asl/build/irsa_role_arn"
  type        = "String"
  value       = aws_iam_role.build.arn
  description = "IAM role ARN for construct-asl build job pods (IRSA)"
  tags        = local.module_tags
}

resource "aws_ssm_parameter" "build_namespace" {
  name        = "${local.ssm_prefix}/construct-asl/build/namespace"
  type        = "String"
  value       = var.namespace
  description = "Kubernetes namespace where construct-asl build jobs run"
  tags        = local.module_tags
}

resource "aws_ssm_parameter" "build_service_account_name" {
  name        = "${local.ssm_prefix}/construct-asl/build/service_account_name"
  type        = "String"
  value       = var.service_account_name
  description = "Kubernetes ServiceAccount name for construct-asl build job pods"
  tags        = local.module_tags
}

resource "aws_ssm_parameter" "build_ecr_repo_name" {
  name        = "${local.ssm_prefix}/construct-asl/build/ecr_repo_name"
  type        = "String"
  value       = var.ecr_repo_name
  description = "ECR repository name for construct-asl agent images"
  tags        = local.module_tags
}

resource "aws_ssm_parameter" "build_s3_bucket_name" {
  name        = "${local.ssm_prefix}/construct-asl/build/s3_bucket_name"
  type        = "String"
  value       = local.s3_bucket_name
  description = "S3 bucket containing build context tarballs for construct-asl build jobs"
  tags        = local.module_tags
}
