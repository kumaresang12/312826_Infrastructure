# =============================================================================
# SSM Parameter Store - Write Outputs for Downstream Pipelines
# =============================================================================
# This file writes Temporal configuration to SSM for consumption by:
# - Application deployments
# - ConfigMap generation pipelines
# - Other dependent services
# =============================================================================

# -----------------------------------------------------------------------------
# Temporal Service Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "temporal_namespace" {
  name        = "${local.ssm_prefix}/temporal/namespace"
  type        = "String"
  value       = kubernetes_namespace.temporal.metadata[0].name
  description = "Kubernetes namespace where Temporal is deployed"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "temporal_external_url" {
  count = local.temporal_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/temporal/external_url"
  type        = "String"
  value       = local.temporal_external_url
  description = "Temporal external URL for Web UI access"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "temporal_frontend_endpoint" {
  name        = "${local.ssm_prefix}/temporal/frontend_endpoint"
  type        = "String"
  value       = "${var.temporal_release_name}-frontend-headless.${kubernetes_namespace.temporal.metadata[0].name}.svc.cluster.local:7233"
  description = "Temporal frontend service endpoint"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "temporal_web_endpoint" {
  name        = "${local.ssm_prefix}/temporal/web_endpoint"
  type        = "String"
  value       = "${var.temporal_release_name}-web.${kubernetes_namespace.temporal.metadata[0].name}.svc.cluster.local:8080"
  description = "Temporal Web UI service endpoint"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "temporal_host" {
  name        = "${local.ssm_prefix}/temporal/host"
  type        = "String"
  value       = "${var.temporal_release_name}-frontend-headless.${kubernetes_namespace.temporal.metadata[0].name}.svc.cluster.local"
  description = "Temporal frontend service host"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "temporal_port" {
  name        = "${local.ssm_prefix}/temporal/port"
  type        = "String"
  value       = "7233"
  description = "Temporal frontend service port"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# -----------------------------------------------------------------------------
# ALB Integration Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "temporal_target_group_arn" {
  name        = "${local.ssm_prefix}/temporal/target_group_arn"
  type        = "String"
  value       = aws_lb_target_group.temporal.arn
  description = "ARN of Temporal ALB target group"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "temporal_listener_rule_arn" {
  name        = "${local.ssm_prefix}/temporal/listener_rule_arn"
  type        = "String"
  value       = aws_lb_listener_rule.temporal.arn
  description = "ARN of Temporal ALB listener rule"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# -----------------------------------------------------------------------------
# Helm Release Metadata
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "temporal_helm_version" {
  name        = "${local.ssm_prefix}/temporal/helm_version"
  type        = "String"
  value       = helm_release.temporal.version
  description = "Deployed Temporal Helm chart version"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "temporal_helm_status" {
  name        = "${local.ssm_prefix}/temporal/helm_status"
  type        = "String"
  value       = helm_release.temporal.status
  description = "Temporal Helm release status"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}
