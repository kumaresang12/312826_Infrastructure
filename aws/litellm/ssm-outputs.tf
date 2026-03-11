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
}

# LiteLLM Host
resource "aws_ssm_parameter" "litellm_host" {
  name        = "${local.ssm_prefix}/litellm/host"
  description = "LiteLLM Proxy internal hostname"
  type        = "String"
  value       = local.litellm_host
  tags        = local.common_tags
  overwrite   = true
}

# LiteLLM Port
resource "aws_ssm_parameter" "litellm_port" {
  name        = "${local.ssm_prefix}/litellm/port"
  description = "LiteLLM Proxy service port"
  type        = "String"
  value       = tostring(local.litellm_port)
  tags        = local.common_tags
  overwrite   = true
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
}

# Namespace Info
resource "aws_ssm_parameter" "litellm_namespace" {
  name        = "${local.ssm_prefix}/litellm/namespace"
  description = "Kubernetes namespace where LiteLLM is deployed"
  type        = "String"
  value       = var.litellm_namespace
  tags        = local.common_tags
  overwrite   = true
}
