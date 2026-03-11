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
    url         = aws_ssm_parameter.litellm_url.name
    host        = aws_ssm_parameter.litellm_host.name
    port        = aws_ssm_parameter.litellm_port.name
    namespace   = aws_ssm_parameter.litellm_namespace.name
    master_key  = var.store_credentials_in_ssm ? aws_ssm_parameter.litellm_master_key[0].name : null
    ui_username = var.store_credentials_in_ssm && var.litellm_ui_username != "" ? aws_ssm_parameter.litellm_ui_username[0].name : null
    ui_password = var.store_credentials_in_ssm && var.litellm_ui_username != "" ? aws_ssm_parameter.litellm_ui_password[0].name : null
  }
}
