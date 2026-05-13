# =============================================================================
# SSM Parameter Store Outputs
# =============================================================================

# LiteLLM Service URL
resource "aws_ssm_parameter" "litellm_url" {
  name        = "${local.ssm_prefix}/litellm/url"
  description = "LiteLLM Proxy internal service URL"
  type        = "String"
  value       = local.litellm_url
  tags        = local.common_tags
  overwrite   = true

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# LiteLLM Host
resource "aws_ssm_parameter" "litellm_host" {
  name        = "${local.ssm_prefix}/litellm/host"
  description = "LiteLLM Proxy internal hostname"
  type        = "String"
  value       = local.litellm_host
  tags        = local.common_tags
  overwrite   = true

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# LiteLLM Port
resource "aws_ssm_parameter" "litellm_port" {
  name        = "${local.ssm_prefix}/litellm/port"
  description = "LiteLLM Proxy service port"
  type        = "String"
  value       = tostring(local.litellm_port)
  tags        = local.common_tags
  overwrite   = true

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# LiteLLM Master Key (as SecureString)
resource "aws_ssm_parameter" "litellm_master_key" {
  count       = var.store_credentials_in_ssm ? 1 : 0
  name        = "${local.ssm_prefix}/litellm/master_key"
  description = "LiteLLM Master Key for admin operations"
  type        = "SecureString"
  value       = local.litellm_master_key
  tags        = local.common_tags
  overwrite   = true

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# LiteLLM UI Username (as SecureString)
resource "aws_ssm_parameter" "litellm_ui_username" {
  count       = var.store_credentials_in_ssm ? 1 : 0
  name        = "${local.ssm_prefix}/litellm/ui_username"
  description = "LiteLLM Admin UI username"
  type        = "SecureString"
  value       = local.litellm_ui_username
  tags        = local.common_tags
  overwrite   = true

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# LiteLLM UI Password (as SecureString)
resource "aws_ssm_parameter" "litellm_ui_password" {
  count       = var.store_credentials_in_ssm ? 1 : 0
  name        = "${local.ssm_prefix}/litellm/ui_password"
  description = "LiteLLM Admin UI password"
  type        = "SecureString"
  value       = local.litellm_ui_password
  tags        = local.common_tags
  overwrite   = true

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# Namespace Info
resource "aws_ssm_parameter" "litellm_namespace" {
  name        = "${local.ssm_prefix}/litellm/namespace"
  description = "Kubernetes namespace where LiteLLM is deployed"
  type        = "String"
  value       = var.litellm_namespace
  tags        = local.common_tags
  overwrite   = true

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# =============================================================================
# ALB Integration Outputs (optional)
# =============================================================================

# LiteLLM External URL (when ALB integration is enabled)
# Pattern: https://{environment_name}.{domain_name}/litellm
resource "aws_ssm_parameter" "litellm_external_url" {
  count       = var.enable_alb_integration && var.domain_name != "" ? 1 : 0
  name        = "${local.ssm_prefix}/litellm/external_url"
  description = "LiteLLM external URL via ALB"
  type        = "String"
  value       = "https://${var.environment_name}.${var.domain_name}${var.litellm_alb_path_pattern}"
  tags        = local.common_tags
  overwrite   = true

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# LiteLLM Target Group ARN (Direct Mode Only)
resource "aws_ssm_parameter" "litellm_target_group_arn" {
  count       = var.enable_alb_integration && !var.use_nginx_ingress ? 1 : 0
  name        = "${local.ssm_prefix}/litellm/target_group_arn"
  description = "LiteLLM ALB Target Group ARN"
  type        = "String"
  value       = aws_lb_target_group.litellm[0].arn
  tags        = local.common_tags
  overwrite   = true

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# LiteLLM Listener Rule ARN (Both modes)
resource "aws_ssm_parameter" "litellm_listener_rule_arn" {
  count       = var.enable_alb_integration && !var.use_nginx_ingress ? 1 : 0
  name        = "${local.ssm_prefix}/litellm/listener_rule_arn"
  description = "LiteLLM ALB Listener Rule ARN (Direct Mode)"
  type        = "String"
  value       = aws_lb_listener_rule.litellm[0].arn
  tags        = local.common_tags
  overwrite   = true

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# LiteLLM Listener Rule ARN (Nginx Mode)
resource "aws_ssm_parameter" "litellm_listener_rule_nginx_arn" {
  count       = var.enable_alb_integration && var.use_nginx_ingress ? 1 : 0
  name        = "${local.ssm_prefix}/litellm/listener_rule_arn"
  description = "LiteLLM ALB Listener Rule ARN (Nginx Mode)"
  type        = "String"
  value       = aws_lb_listener_rule.litellm_nginx[0].arn
  tags        = local.common_tags
  overwrite   = true

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}
