# =============================================================================
# SSM Parameter Store Outputs
# =============================================================================

resource "aws_ssm_parameter" "dynatrace_namespace" {
  count = var.enable_dynatrace ? 1 : 0

  name        = "${local.ssm_prefix}/dynatrace/namespace"
  type        = "String"
  value       = kubernetes_namespace.dynatrace[0].metadata[0].name
  description = "Kubernetes namespace where Dynatrace is deployed"
  overwrite   = true

  tags = local.common_tags
}
