# =============================================================================
# SSM Parameter Store - Write Outputs for Downstream Pipelines
# =============================================================================
# This file writes Keycloak configuration to SSM for consumption by:
# - Application deployments (e.g., Temporal, OPA)
# - ConfigMap generation pipelines
# - Services using the keycloak/keycloak OpenTofu provider
# =============================================================================

# -----------------------------------------------------------------------------
# Keycloak Service Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "keycloak_namespace" {
  name        = "${local.ssm_prefix}/keycloak/namespace"
  type        = "String"
  value       = kubernetes_namespace.keycloak.metadata[0].name
  description = "Kubernetes namespace where Keycloak is deployed"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "keycloak_endpoint" {
  name        = "${local.ssm_prefix}/keycloak/endpoint"
  type        = "String"
  value       = "keycloak.${kubernetes_namespace.keycloak.metadata[0].name}.svc.cluster.local:${var.keycloak_service_port}"
  description = "Keycloak internal service endpoint"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "keycloak_host" {
  name        = "${local.ssm_prefix}/keycloak/host"
  type        = "String"
  value       = "keycloak.${kubernetes_namespace.keycloak.metadata[0].name}.svc.cluster.local"
  description = "Keycloak internal service host"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "keycloak_port" {
  name        = "${local.ssm_prefix}/keycloak/port"
  type        = "String"
  value       = tostring(var.keycloak_service_port)
  description = "Keycloak service port"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# -----------------------------------------------------------------------------
# Keycloak External URL (for keycloak/keycloak provider in downstream pipelines)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "keycloak_external_url" {
  count = local.keycloak_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/external_url"
  type        = "String"
  value       = local.keycloak_external_url
  description = "Keycloak external URL for provider authentication"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "keycloak_realm_url" {
  count = local.keycloak_realm_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/realm_url"
  type        = "String"
  value       = local.keycloak_realm_url
  description = "Keycloak realm URL for OIDC configuration"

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
resource "aws_ssm_parameter" "keycloak_target_group_arn" {
  count = var.enable_alb_integration ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/target_group_arn"
  type        = "String"
  value       = aws_lb_target_group.keycloak[0].arn
  description = "ARN of Keycloak ALB target group"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "keycloak_listener_rule_arn" {
  count = var.enable_alb_integration ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/listener_rule_arn"
  type        = "String"
  value       = aws_lb_listener_rule.keycloak[0].arn
  description = "ARN of Keycloak ALB listener rule"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# -----------------------------------------------------------------------------
# Keycloak Configuration Outputs
# -----------------------------------------------------------------------------
# NOTE: Admin credentials support rotation. After initial deployment, update
# credentials via Keycloak console + SSM/GitHub secrets directly. The lifecycle
# block prevents Terraform from reverting manually rotated credentials.
resource "aws_ssm_parameter" "keycloak_admin_user" {
  name        = "${local.ssm_prefix}/keycloak/admin_user"
  type        = "SecureString"
  value       = var.keycloak_admin_user
  description = "Keycloak admin username"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      value,
      tags["EnvironmentType"],
    ]
  }
}