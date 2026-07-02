# =============================================================================
# Construct ASL — Agent Runtime Infrastructure (EKS Fargate)
# =============================================================================
# Creates the AWS-side infrastructure for running deployed agents as ephemeral
# Fargate pods within the existing EKS cluster:
#
#   1. Fargate pod execution role — IAM role Fargate assumes to pull images
#      from ECR and write logs to CloudWatch.
#   2. EKS Fargate profile — tells the cluster to schedule pods in the
#      agents namespace onto Fargate nodes (VM-level isolation per pod).
#   3. IRSA role for deploy-service pod — allows the deploy-service to call
#      ECR DescribeImages to verify an agent image exists before deploying it.
#
# K8s resources (agents namespace, deploy-service RBAC, ServiceAccount
# annotations) are managed by the deploy-service application manifests.
# =============================================================================

data "aws_ssm_parameter" "eks_cluster_name" {
  name = "${local.ssm_prefix}/eks/cluster_name"
}

# =============================================================================
# Fargate pod execution role
# =============================================================================
# Fargate assumes this role (not the pod's IRSA role) to pull the container
# image from ECR and ship logs to CloudWatch before the pod starts.

resource "aws_iam_role" "fargate_execution" {
  name = "${var.environment_name}-construct-asl-fargate-execution"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "eks-fargate-pods.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-construct-asl-fargate-execution"
  })
}

resource "aws_iam_role_policy_attachment" "fargate_execution" {
  role       = aws_iam_role.fargate_execution.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSFargatePodExecutionRolePolicy"
}

# =============================================================================
# EKS Fargate profile — agents namespace
# =============================================================================

resource "aws_eks_fargate_profile" "agents" {
  cluster_name           = data.aws_ssm_parameter.eks_cluster_name.value
  fargate_profile_name   = "${var.environment_name}-construct-asl-agents"
  pod_execution_role_arn = aws_iam_role.fargate_execution.arn

  selector {
    namespace = var.agents_namespace
  }

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-construct-asl-agents"
  })
}

# =============================================================================
# IRSA — IAM role for deploy-service pod
# =============================================================================
# The deploy-service verifies agent images exist in ECR before deploying them.
# All other deploy operations (creating Deployments, Services) use the pod's
# K8s ServiceAccount token — no AWS credentials needed.

resource "aws_iam_role" "deploy_service" {
  name = "${var.environment_name}-construct-asl-deploy-service-irsa"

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
            "${local.oidc_issuer_id}:sub" = "system:serviceaccount:${var.namespace}:${var.deploy_service_account_name}"
            "${local.oidc_issuer_id}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-construct-asl-deploy-service-irsa"
  })
}

data "aws_iam_policy_document" "deploy_service" {
  statement {
    sid       = "ECRAuthToken"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid    = "ECRDescribe"
    effect = "Allow"
    actions = [
      "ecr:DescribeImages",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
    ]
    resources = [
      "arn:aws:ecr:${var.aws_region}:${data.aws_caller_identity.current.account_id}:repository/${var.ecr_repo_name}"
    ]
  }
}

resource "aws_iam_policy" "deploy_service" {
  name        = "${var.environment_name}-construct-asl-deploy-service-policy"
  description = "Allows construct-asl deploy-service pod to verify agent images in ECR"
  policy      = data.aws_iam_policy_document.deploy_service.json
  tags        = local.module_tags
}

resource "aws_iam_role_policy_attachment" "deploy_service" {
  role       = aws_iam_role.deploy_service.name
  policy_arn = aws_iam_policy.deploy_service.arn
}

# =============================================================================
# SSM Parameters
# =============================================================================

resource "aws_ssm_parameter" "agents_namespace" {
  name        = "${local.ssm_prefix}/construct-asl/agents/namespace"
  type        = "String"
  value       = var.agents_namespace
  description = "Kubernetes namespace where construct-asl agent pods run (Fargate)"
  tags        = local.module_tags
}

resource "aws_ssm_parameter" "fargate_execution_role_arn" {
  name        = "${local.ssm_prefix}/construct-asl/agents/fargate_execution_role_arn"
  type        = "String"
  value       = aws_iam_role.fargate_execution.arn
  description = "Fargate pod execution role ARN for construct-asl agent pods"
  tags        = local.module_tags
}

resource "aws_ssm_parameter" "deploy_service_irsa_role_arn" {
  name        = "${local.ssm_prefix}/construct-asl/deploy/irsa_role_arn"
  type        = "String"
  value       = aws_iam_role.deploy_service.arn
  description = "IAM role ARN for construct-asl deploy-service pod (IRSA)"
  tags        = local.module_tags
}

resource "aws_ssm_parameter" "deploy_service_account_name" {
  name        = "${local.ssm_prefix}/construct-asl/deploy/service_account_name"
  type        = "String"
  value       = var.deploy_service_account_name
  description = "Kubernetes ServiceAccount name for the construct-asl deploy-service pod"
  tags        = local.module_tags
}
