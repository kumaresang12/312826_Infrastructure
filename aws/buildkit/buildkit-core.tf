data "aws_caller_identity" "current" {}

# =============================================================================
# Namespace
# =============================================================================

resource "kubernetes_namespace" "agent_builds" {
  metadata {
    name = var.buildkit_namespace
    labels = {
      "app.kubernetes.io/name"       = "buildkit"
      "app.kubernetes.io/managed-by" = "terraform"
      "environment"                  = var.environment_name
    }
  }
}

# =============================================================================
# IRSA — IAM Role for BuildKit job pods
# =============================================================================

data "aws_iam_policy_document" "buildkit_assume_role" {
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
      values   = ["system:serviceaccount:${var.buildkit_namespace}:${var.buildkit_service_account}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer_id}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "buildkit" {
  name               = "${var.environment_name}-buildkit-irsa"
  assume_role_policy = data.aws_iam_policy_document.buildkit_assume_role.json
  tags               = local.common_tags
}

data "aws_iam_policy_document" "buildkit" {
  # ECR auth token — account-level, required for any ECR push/pull
  statement {
    sid     = "ECRAuthToken"
    effect  = "Allow"
    actions = ["ecr:GetAuthorizationToken"]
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

  # S3 — read agent build artefacts from the VSCode uploads bucket.
  # construct-uploads/ contains the agent source tarball.
  # The build may also reference a second prefix (markdown/skills/prompts files).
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

resource "aws_iam_policy" "buildkit" {
  name        = "${var.environment_name}-buildkit-policy"
  description = "Allows BuildKit job pods to read S3 build contexts and push to ECR"
  policy      = data.aws_iam_policy_document.buildkit.json
  tags        = local.common_tags
}

resource "aws_iam_role_policy_attachment" "buildkit" {
  role       = aws_iam_role.buildkit.name
  policy_arn = aws_iam_policy.buildkit.arn
}

# =============================================================================
# Kubernetes ServiceAccount — annotated with IRSA role
# =============================================================================

resource "kubernetes_service_account" "buildkit" {
  metadata {
    name      = var.buildkit_service_account
    namespace = kubernetes_namespace.agent_builds.metadata[0].name
    annotations = {
      "eks.amazonaws.com/role-arn" = aws_iam_role.buildkit.arn
    }
    labels = {
      "app.kubernetes.io/name"       = "buildkit"
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }
}

# =============================================================================
# RBAC — Allow Canvas backend to manage Jobs in agent-builds namespace
# =============================================================================

resource "kubernetes_role" "canvas_job_creator" {
  metadata {
    name      = "canvas-job-creator"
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

resource "kubernetes_role_binding" "canvas_job_creator" {
  metadata {
    name      = "canvas-job-creator"
    namespace = kubernetes_namespace.agent_builds.metadata[0].name
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Role"
    name      = kubernetes_role.canvas_job_creator.metadata[0].name
  }

  subject {
    kind      = "ServiceAccount"
    name      = var.job_creator_service_account
    namespace = var.job_creator_namespace
  }
}

# =============================================================================
# NetworkPolicy — Build jobs need outbound HTTPS only; deny all ingress
# =============================================================================

# =============================================================================
# SSM — Publish role ARN for consumption by downstream services
# =============================================================================

resource "aws_ssm_parameter" "buildkit_irsa_role_arn" {
  name        = "${local.ssm_prefix}/buildkit/irsa/role_arn"
  type        = "String"
  value       = aws_iam_role.buildkit.arn
  description = "IAM role ARN for BuildKit job pods (IRSA)"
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
