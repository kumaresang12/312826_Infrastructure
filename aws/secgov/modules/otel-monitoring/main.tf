# =============================================================================
# OTel Monitoring Sub-Module — ADOT Collector + IAM
# =============================================================================
# Deploys the AWS Distro for OpenTelemetry (ADOT) Collector on EKS via Helm.
# Provisions the IRSA role, Kubernetes namespace, ServiceAccount, and ConfigMap.
# =============================================================================

# ---------------------------------------------------------------------------
# Namespace
# ---------------------------------------------------------------------------
resource "kubernetes_namespace" "adot" {
  metadata {
    name = var.adot_namespace

    labels = {
      name        = var.adot_namespace
      environment = var.environment_name
      managed-by  = "terraform"
    }
  }
}

# ---------------------------------------------------------------------------
# ServiceAccount — annotated for IRSA so the collector can write to CloudWatch
# ---------------------------------------------------------------------------
resource "kubernetes_service_account" "adot_collector" {
  metadata {
    name      = var.adot_service_account_name
    namespace = kubernetes_namespace.adot.metadata[0].name

    annotations = {
      "eks.amazonaws.com/role-arn" = aws_iam_role.adot_collector.arn
    }

    labels = {
      app         = "adot-collector"
      environment = var.environment_name
      managed-by  = "terraform"
    }
  }

  depends_on = [aws_iam_role.adot_collector]
}

# ---------------------------------------------------------------------------
# ADOT Collector ConfigMap
# Rendered from the config template file in this module
# ---------------------------------------------------------------------------
resource "kubernetes_config_map" "adot_collector_config" {
  metadata {
    name      = "adot-collector-config"
    namespace = kubernetes_namespace.adot.metadata[0].name

    labels = {
      app         = "adot-collector"
      environment = var.environment_name
      managed-by  = "terraform"
    }
  }

  data = {
    "relay" = templatefile("${path.module}/config/adot-collector-config.yaml", {
      aws_region           = var.aws_region
      environment_name     = var.environment_name
      cloudwatch_namespace = var.cloudwatch_metric_namespace
      log_group_prefix     = var.consumer_log_group_prefix
      kafka_namespace      = var.kafka_namespace
      kafka_exporter_port  = var.kafka_exporter_port
    })
  }

  depends_on = [kubernetes_namespace.adot]
}

# ---------------------------------------------------------------------------
# ADOT Collector — Helm release
# Uses the opentelemetry-collector chart; image overridden to the ADOT image.
# ---------------------------------------------------------------------------
resource "helm_release" "adot_collector" {
  name       = var.adot_release_name
  repository = "https://open-telemetry.github.io/opentelemetry-helm-charts"
  chart      = "opentelemetry-collector"
  version    = var.adot_chart_version
  namespace  = kubernetes_namespace.adot.metadata[0].name
  timeout    = 600
  wait       = false

  set {
    name  = "image.repository"
    value = "public.ecr.aws/aws-observability/aws-otel-collector"
  }
  set {
    name  = "image.tag"
    value = var.adot_image_tag
  }
  set {
    name  = "mode"
    value = var.adot_deployment_mode
  }
  set {
    name  = "serviceAccount.create"
    value = "false"
  }
  set {
    name  = "serviceAccount.name"
    value = kubernetes_service_account.adot_collector.metadata[0].name
  }
  set {
    name  = "configMap.create"
    value = "false"
  }
  set {
    name  = "configMap.existingName"
    value = kubernetes_config_map.adot_collector_config.metadata[0].name
  }
  set {
    name  = "resources.requests.cpu"
    value = var.adot_resources.requests_cpu
  }
  set {
    name  = "resources.requests.memory"
    value = var.adot_resources.requests_memory
  }
  set {
    name  = "resources.limits.cpu"
    value = var.adot_resources.limits_cpu
  }
  set {
    name  = "resources.limits.memory"
    value = var.adot_resources.limits_memory
  }

  depends_on = [
    kubernetes_namespace.adot,
    kubernetes_service_account.adot_collector,
    kubernetes_config_map.adot_collector_config,
    aws_iam_role_policy_attachment.adot_collector,
  ]
}

# ---------------------------------------------------------------------------
# RBAC — ClusterRole + ClusterRoleBinding for ADOT Collector
# Grants minimum permissions for Prometheus scraping and resource detection.
# ---------------------------------------------------------------------------
resource "kubernetes_cluster_role" "adot_collector" {
  metadata {
    name = "adot-collector-${var.environment_name}"
    labels = {
      app        = "adot-collector"
      managed-by = "terraform"
    }
  }

  rule {
    api_groups = [""]
    resources  = ["nodes", "nodes/proxy", "nodes/metrics", "services", "endpoints", "pods"]
    verbs      = ["get", "list", "watch"]
  }

  rule {
    api_groups = [""]
    resources  = ["configmaps"]
    verbs      = ["get"]
  }

  rule {
    non_resource_urls = ["/metrics"]
    verbs             = ["get"]
  }
}

resource "kubernetes_cluster_role_binding" "adot_collector" {
  metadata {
    name = "adot-collector-${var.environment_name}"
    labels = {
      app        = "adot-collector"
      managed-by = "terraform"
    }
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = kubernetes_cluster_role.adot_collector.metadata[0].name
  }

  subject {
    kind      = "ServiceAccount"
    name      = kubernetes_service_account.adot_collector.metadata[0].name
    namespace = kubernetes_namespace.adot.metadata[0].name
  }
}

# ---------------------------------------------------------------------------
# RBAC — ClusterRole + ClusterRoleBinding for ADOT Collector
# Grants minimum permissions for Prometheus scraping and resource detection.
# ---------------------------------------------------------------------------
resource "kubernetes_cluster_role" "adot_collector" {
  metadata {
    name = "adot-collector-${var.environment_name}"
    labels = {
      app        = "adot-collector"
      managed-by = "terraform"
    }
  }

  rule {
    api_groups = [""]
    resources  = ["nodes", "nodes/proxy", "nodes/metrics", "services", "endpoints", "pods"]
    verbs      = ["get", "list", "watch"]
  }

  rule {
    api_groups = [""]
    resources  = ["configmaps"]
    verbs      = ["get"]
  }

  rule {
    non_resource_urls = ["/metrics"]
    verbs             = ["get"]
  }
}

resource "kubernetes_cluster_role_binding" "adot_collector" {
  metadata {
    name = "adot-collector-${var.environment_name}"
    labels = {
      app        = "adot-collector"
      managed-by = "terraform"
    }
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = kubernetes_cluster_role.adot_collector.metadata[0].name
  }

  subject {
    kind      = "ServiceAccount"
    name      = kubernetes_service_account.adot_collector.metadata[0].name
    namespace = kubernetes_namespace.adot.metadata[0].name
  }
}

# ---------------------------------------------------------------------------
# IAM — IRSA role for ADOT Collector
# ---------------------------------------------------------------------------
data "aws_caller_identity" "current" {}

data "aws_iam_policy_document" "adot_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.eks_oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${replace(var.eks_oidc_provider_url, "https://", "")}:sub"
      values   = ["system:serviceaccount:${var.adot_namespace}:${var.adot_service_account_name}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${replace(var.eks_oidc_provider_url, "https://", "")}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "adot_collector" {
  name               = "riai-${var.environment_name}-adot-collector"
  assume_role_policy = data.aws_iam_policy_document.adot_assume_role.json

  tags = merge(var.tags, {
    Name = "riai-${var.environment_name}-adot-collector"
  })
}

data "aws_iam_policy_document" "adot_collector_policy" {
  statement {
    sid     = "CloudWatchPutMetricData"
    effect  = "Allow"
    actions = ["cloudwatch:PutMetricData"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "cloudwatch:namespace"
      values = [
        var.cloudwatch_metric_namespace,
        "${var.cloudwatch_metric_namespace}/Logs",
      ]
    }
  }

  statement {
    sid    = "CloudWatchLogs"
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogGroups",
      "logs:DescribeLogStreams",
    ]
    resources = [
      "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/otel/*",
      "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:${var.consumer_log_group_prefix}/*",
    ]
  }

  statement {
    sid    = "XRayTraces"
    effect = "Allow"
    actions = [
      "xray:PutTraceSegments",
      "xray:PutTelemetryRecords",
      "xray:GetSamplingRules",
      "xray:GetSamplingTargets",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "EKSDescribeCluster"
    effect = "Allow"
    actions = ["eks:DescribeCluster"]
    resources = [
      "arn:aws:eks:${var.aws_region}:${data.aws_caller_identity.current.account_id}:cluster/${var.eks_cluster_name}"
    ]
  }
}

resource "aws_iam_policy" "adot_collector" {
  name        = "riai-${var.environment_name}-adot-collector-policy"
  description = "Least-privilege policy for ADOT Collector IRSA role — CloudWatch + X-Ray + Logs"
  policy      = data.aws_iam_policy_document.adot_collector_policy.json

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "adot_collector" {
  role       = aws_iam_role.adot_collector.name
  policy_arn = aws_iam_policy.adot_collector.arn
}
