# =============================================================================
# SSM Parameter Store - Write Outputs for Downstream Pipelines
# =============================================================================
# This file writes OpenViking configuration to SSM for consumption by:
# - Application deployments
# - ConfigMap generation pipelines
# - Other dependent services
# =============================================================================

# -----------------------------------------------------------------------------
# OpenViking Service Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "openviking_namespace" {
  name        = "${local.ssm_prefix}/openviking/namespace"
  type        = "String"
  value       = kubernetes_namespace.openviking.metadata[0].name
  description = "Kubernetes namespace where OpenViking is deployed"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "openviking_external_url" {
  count = local.openviking_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/openviking/external_url"
  type        = "String"
  value       = local.openviking_external_url
  description = "OpenViking external URL for API access"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "openviking_endpoint" {
  name        = "${local.ssm_prefix}/openviking/endpoint"
  type        = "String"
  value       = "${var.openviking_release_name}.${kubernetes_namespace.openviking.metadata[0].name}.svc.cluster.local:${var.openviking_service_port}"
  description = "OpenViking internal service endpoint"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "openviking_host" {
  name        = "${local.ssm_prefix}/openviking/host"
  type        = "String"
  value       = "${var.openviking_release_name}.${kubernetes_namespace.openviking.metadata[0].name}.svc.cluster.local"
  description = "OpenViking internal service host"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "openviking_port" {
  name        = "${local.ssm_prefix}/openviking/port"
  type        = "String"
  value       = tostring(var.openviking_service_port)
  description = "OpenViking service port"

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Helm Release Metadata
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "openviking_version" {
  name        = "${local.ssm_prefix}/openviking/version"
  type        = "String"
  value       = var.openviking_version
  description = "Deployed OpenViking version"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "openviking_helm_status" {
  name        = "${local.ssm_prefix}/openviking/helm_status"
  type        = "String"
  value       = helm_release.openviking.status
  description = "OpenViking Helm release status"

  tags = local.common_tags
}
