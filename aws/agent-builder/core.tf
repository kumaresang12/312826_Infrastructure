data "aws_caller_identity" "current" {}

# =============================================================================
# Namespace
# =============================================================================

resource "kubernetes_namespace" "agent_builds" {
  metadata {
    name = var.namespace
    labels = {
      "app.kubernetes.io/name"       = "agent-builder"
      "app.kubernetes.io/managed-by" = "opentofu"
      "environment"                  = var.environment_name
    }
  }
}

# =============================================================================
# IRSA — IAM Role for build job pods
# =============================================================================

data "aws_iam_policy_document" "agent_builder_assume_role" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    effect  = "Allow"

    principals {
      type        = "Federated"
      identifiers = [local.eks_oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer_id}:sub"
      values   = ["system:serviceaccount:${var.namespace}:${var.service_account_name}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer_id}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "agent_builder" {
  name               = "${var.environment_name}-agent-builder-irsa"
  assume_role_policy = data.aws_iam_policy_document.agent_builder_assume_role.json
  tags               = local.common_tags
}

data "aws_iam_policy_document" "agent_builder" {
  # ECR auth token — account-level, required for any ECR push/pull
  statement {
    sid       = "ECRAuthToken"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  # ECR push — target agent image repository only
  statement {
    sid    = "ECRPush"
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
      # Pull base layers from the same repo (layer deduplication)
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchGetImage",
    ]
    resources = [
      "arn:aws:ecr:${var.aws_region}:${data.aws_caller_identity.current.account_id}:repository/${var.ecr_repo_name}"
    ]
  }

  # S3 — read agent build artefacts from the uploads bucket.
  # Granting read on the full bucket scope to avoid repeated policy updates
  # if additional prefixes are used during the build.
  # TODO: tighten to specific prefixes once the full build context layout is confirmed.
  statement {
    sid    = "S3BuildContext"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:HeadObject",
    ]
    resources = ["arn:aws:s3:::${local.s3_build_bucket}/*"]
  }
}

resource "aws_iam_policy" "agent_builder" {
  name        = "${var.environment_name}-agent-builder-policy"
  description = "Allows build job pods to read S3 build contexts and push to ECR"
  policy      = data.aws_iam_policy_document.agent_builder.json
  tags        = local.common_tags
}

resource "aws_iam_role_policy_attachment" "agent_builder" {
  role       = aws_iam_role.agent_builder.name
  policy_arn = aws_iam_policy.agent_builder.arn
}

# =============================================================================
# Kubernetes ServiceAccount — annotated with IRSA role
# =============================================================================

resource "kubernetes_service_account" "agent_builder" {
  metadata {
    name      = var.service_account_name
    namespace = kubernetes_namespace.agent_builds.metadata[0].name
    annotations = {
      "eks.amazonaws.com/role-arn" = aws_iam_role.agent_builder.arn
    }
    labels = {
      "app.kubernetes.io/name"       = "agent-builder"
      "app.kubernetes.io/managed-by" = "opentofu"
    }
  }
}

# =============================================================================
# RBAC — Allow the triggering service to manage Jobs in agent-builds namespace
# =============================================================================

resource "kubernetes_role" "job_creator" {
  metadata {
    name      = "job-creator"
    namespace = kubernetes_namespace.agent_builds.metadata[0].name
  }

  rule {
    api_groups = ["batch"]
    resources  = ["jobs"]
    verbs      = ["create", "get", "list", "watch", "delete"]
  }

  # Pod access needed to poll job completion and retrieve build logs
  rule {
    api_groups = [""]
    resources  = ["pods", "pods/log"]
    verbs      = ["get", "list", "watch"]
  }
}

resource "kubernetes_role_binding" "job_creator" {
  metadata {
    name      = "job-creator"
    namespace = kubernetes_namespace.agent_builds.metadata[0].name
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Role"
    name      = kubernetes_role.job_creator.metadata[0].name
  }

  subject {
    kind      = "ServiceAccount"
    name      = var.job_creator_service_account
    namespace = var.job_creator_namespace
  }
}

# =============================================================================
# SSM — Publish role ARN for consumption by downstream services
# =============================================================================

resource "aws_ssm_parameter" "agent_builder_irsa_role_arn" {
  name        = "${local.ssm_prefix}/agent-builder/irsa/role_arn"
  type        = "String"
  value       = aws_iam_role.agent_builder.arn
  description = "IAM role ARN for agent build job pods (IRSA)"
  tags        = local.common_tags
}

resource "aws_ssm_parameter" "agent_builder_namespace" {
  name        = "${local.ssm_prefix}/agent-builder/namespace"
  type        = "String"
  value       = var.namespace
  description = "Kubernetes namespace where agent build jobs run"
  tags        = local.common_tags
}

resource "aws_ssm_parameter" "agent_builder_service_account" {
  name        = "${local.ssm_prefix}/agent-builder/service_account_name"
  type        = "String"
  value       = var.service_account_name
  description = "Kubernetes ServiceAccount name for agent build job pods"
  tags        = local.common_tags
}

# =============================================================================
# NetworkPolicy — Build jobs need outbound HTTPS only; deny all ingress
# =============================================================================

resource "kubernetes_network_policy" "agent_builds" {
  metadata {
    name      = "agent-builds-network-policy"
    namespace = kubernetes_namespace.agent_builds.metadata[0].name
  }

  spec {
    pod_selector {} # applies to all pods in namespace

    policy_types = ["Ingress", "Egress"]

    # Deny all ingress — build jobs are fire-and-forget, nothing calls into them
    # (no ingress rules = deny all)

    # Allow egress to kube-dns for hostname resolution
    egress {
      ports {
        port     = "53"
        protocol = "UDP"
      }
      ports {
        port     = "53"
        protocol = "TCP"
      }
    }

    # Allow egress HTTPS — covers S3, ECR, and base image registries (Docker Hub, GHCR)
    egress {
      ports {
        port     = "443"
        protocol = "TCP"
      }
    }
  }
}
