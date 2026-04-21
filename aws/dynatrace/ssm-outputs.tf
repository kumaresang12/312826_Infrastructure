# =============================================================================
# SSM Parameter Store Outputs
# =============================================================================

resource "aws_ssm_parameter" "dynatrace_namespace" {
  name        = "${local.ssm_prefix}/dynatrace/namespace"
  description = "Kubernetes namespace where Dynatrace is deployed"
  type        = "String"
  value       = kubernetes_namespace.dynatrace.metadata[0].name
  overwrite   = true
  tags        = local.common_tags
}

# NOTE: api_url is account-level (same Dynatrace tenant for all environments
# in the account) but stored per-environment for pipeline consistency.
resource "aws_ssm_parameter" "dynatrace_api_url" {
  name        = "${local.ssm_prefix}/dynatrace/api_url"
  description = "Dynatrace tenant API URL"
  type        = "String"
  value       = var.dynatrace_api_url
  overwrite   = true
  tags        = local.common_tags
}
