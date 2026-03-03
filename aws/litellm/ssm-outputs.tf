# =============================================================================
# SSM Parameter Store Outputs
# =============================================================================

# LiteLLM Service URL
resource "aws_ssm_parameter" "litellm_url" {
  name        = "/rai/${var.product}/${var.environment_name}/litellm/url"
  description = "LiteLLM Proxy internal service URL"
  type        = "String"
  value       = local.litellm_url
  tags        = local.common_tags
  overwrite   = true
}

# LiteLLM Host
resource "aws_ssm_parameter" "litellm_host" {
  name        = "/rai/${var.product}/${var.environment_name}/litellm/host"
  description = "LiteLLM Proxy internal hostname"
  type        = "String"
  value       = local.litellm_host
  tags        = local.common_tags
  overwrite   = true
}

# LiteLLM Port
resource "aws_ssm_parameter" "litellm_port" {
  name        = "/rai/${var.product}/${var.environment_name}/litellm/port"
  description = "LiteLLM Proxy service port"
  type        = "String"
  value       = tostring(local.litellm_port)
  tags        = local.common_tags
  overwrite   = true
}

# LiteLLM Master Key (als SecureString)
resource "aws_ssm_parameter" "litellm_master_key" {
  count       = var.store_credentials_in_ssm ? 1 : 0
  name        = "/rai/${var.product}/${var.environment_name}/litellm/master_key"
  description = "LiteLLM Master Key for admin operations"
  type        = "SecureString"
  value       = var.litellm_master_key != "" ? var.litellm_master_key : random_password.litellm_master_key[0].result
  tags        = local.common_tags
  overwrite   = true
}

# Namespace Info
resource "aws_ssm_parameter" "litellm_namespace" {
  name        = "/rai/${var.product}/${var.environment_name}/litellm/namespace"
  description = "Kubernetes namespace where LiteLLM is deployed"
  type        = "String"
  value       = var.litellm_namespace
  tags        = local.common_tags
  overwrite   = true
}
