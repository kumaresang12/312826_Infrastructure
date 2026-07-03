# =============================================================================
# Outputs
# =============================================================================

output "litellm_namespace" {
  description = "Kubernetes namespace where LiteLLM is deployed"
  value       = var.litellm_namespace
}

output "litellm_release_name" {
  description = "LiteLLM Helm release name"
  value       = helm_release.litellm.name
}

output "litellm_service_name" {
  description = "LiteLLM Kubernetes service name"
  value       = "${var.litellm_release_name}-litellm-helm"
}

output "litellm_host" {
  description = "LiteLLM internal hostname"
  value       = local.litellm_host
}

output "litellm_port" {
  description = "LiteLLM service port"
  value       = local.litellm_port
}

output "litellm_url" {
  description = "LiteLLM internal service URL"
  value       = local.litellm_url
}

output "litellm_ingress_host" {
  description = "LiteLLM ingress hostname (if enabled)"
  value       = var.litellm_ingress_enabled ? var.litellm_ingress_host : null
}

output "litellm_helm_release" {
  description = "Helm release information"
  value = {
    name      = helm_release.litellm.name
    namespace = helm_release.litellm.namespace
    version   = helm_release.litellm.version
    status    = helm_release.litellm.status
  }
}

output "litellm_ssm_parameters" {
  description = "SSM Parameter paths for LiteLLM"
  value = {
    url       = aws_ssm_parameter.litellm_url.name
    host      = aws_ssm_parameter.litellm_host.name
    port      = aws_ssm_parameter.litellm_port.name
    namespace = aws_ssm_parameter.litellm_namespace.name
  }
}

# =============================================================================
# ALB Integration Outputs
# =============================================================================

output "litellm_target_group_arn" {
  description = "ARN of the LiteLLM ALB target group (Direct mode only)"
  value       = try(aws_lb_target_group.litellm[0].arn, null)
}

output "litellm_target_group_name" {
  description = "Name of the LiteLLM ALB target group (Direct mode only)"
  value       = try(aws_lb_target_group.litellm[0].name, null)
}

output "litellm_listener_rule_arn" {
  description = "ARN of the LiteLLM ALB listener rule"
  value       = var.use_nginx_ingress ? try(aws_lb_listener_rule.litellm_nginx[0].arn, null) : try(aws_lb_listener_rule.litellm[0].arn, null)
}

output "litellm_alb_path" {
  description = "ALB path pattern for LiteLLM (if ALB integration enabled)"
  value       = var.enable_alb_integration ? var.litellm_alb_path_pattern : null
}

output "litellm_external_url" {
  description = "External URL for LiteLLM via ALB"
  value       = var.enable_alb_integration && var.domain_name != "" ? "https://${local.url_subdomain}.${var.domain_name}${var.litellm_alb_path_pattern}" : null
  sensitive   = true
}

output "litellm_alb_mode" {
  description = "ALB integration mode: 'nginx' or 'direct'"
  value       = var.enable_alb_integration ? (var.use_nginx_ingress ? "nginx" : "direct") : null
}

# =============================================================================
# IRSA Outputs
# =============================================================================

output "litellm_irsa_role_arn" {
  description = "ARN of the IAM role for LiteLLM pods (IRSA)"
  value       = try(aws_iam_role.litellm[0].arn, null)
}

output "litellm_service_account_name" {
  description = "Kubernetes ServiceAccount name for LiteLLM"
  value       = local.litellm_sa_name != "" ? local.litellm_sa_name : null
}

# =============================================================================
# Teams & Keys Outputs
# =============================================================================

output "litellm_api_key_ssm_paths" {
  description = "SSM Parameter Store paths for LiteLLM API keys (keyed by alias)"
  value = {
    for k in var.litellm_keys :
    k.key_alias => "${local.ssm_prefix}/litellm/keys/${k.key_alias}"
  }
}
