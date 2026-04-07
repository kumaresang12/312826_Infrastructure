# =============================================================================
# IAM — IRSA Role for ADOT Collector
# =============================================================================
# Grants the ADOT Collector pod permission to:
#   - Emit metrics to CloudWatch (PutMetricData)
#   - Write logs to CloudWatch Logs
#   - Send traces to X-Ray
#   - Read EKS cluster info (for resource detection)
# =============================================================================

data "aws_iam_policy_document" "adot_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [data.aws_ssm_parameter.eks_oidc_provider_arn.value]
    }

    condition {
      test     = "StringEquals"
      variable = "${replace(data.aws_ssm_parameter.eks_oidc_provider_url.value, "https://", "")}:sub"
      values = [
        "system:serviceaccount:${var.adot_namespace}:${var.adot_service_account_name}"
      ]
    }

    condition {
      test     = "StringEquals"
      variable = "${replace(data.aws_ssm_parameter.eks_oidc_provider_url.value, "https://", "")}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "adot_collector" {
  name               = "riai-${var.environment_name}-adot-collector"
  assume_role_policy = data.aws_iam_policy_document.adot_assume_role.json

  tags = merge(local.common_tags, {
    Name = "riai-${var.environment_name}-adot-collector"
  })
}

# ----------------------------------------------------------------------------
# CloudWatch — metrics, logs, and X-Ray
# ----------------------------------------------------------------------------
data "aws_iam_policy_document" "adot_collector_policy" {
  # CloudWatch Metrics
  statement {
    sid    = "CloudWatchPutMetricData"
    effect = "Allow"
    actions = [
      "cloudwatch:PutMetricData",
    ]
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

  # CloudWatch Logs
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

  # X-Ray Traces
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

  # EKS — resource detection (describe cluster for metadata enrichment)
  statement {
    sid    = "EKSDescribeCluster"
    effect = "Allow"
    actions = [
      "eks:DescribeCluster",
    ]
    resources = [
      "arn:aws:eks:${var.aws_region}:${data.aws_caller_identity.current.account_id}:cluster/${local.eks_cluster_name}"
    ]
  }
}

resource "aws_iam_policy" "adot_collector" {
  name        = "riai-${var.environment_name}-adot-collector-policy"
  description = "Least-privilege policy for ADOT Collector IRSA role — CloudWatch + X-Ray + Logs"
  policy      = data.aws_iam_policy_document.adot_collector_policy.json

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "adot_collector" {
  role       = aws_iam_role.adot_collector.name
  policy_arn = aws_iam_policy.adot_collector.arn
}
