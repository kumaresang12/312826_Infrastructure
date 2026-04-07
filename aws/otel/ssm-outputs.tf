# =============================================================================
# SSM Parameter Store — Write OTEL Outputs for Downstream Consumers
# =============================================================================

resource "aws_ssm_parameter" "adot_namespace" {
  name        = "${local.ssm_prefix}/otel/adot_namespace"
  type        = "String"
  value       = kubernetes_namespace.adot.metadata[0].name
  description = "Kubernetes namespace where the ADOT Collector is deployed"
  tags        = local.common_tags
  overwrite   = true
}

resource "aws_ssm_parameter" "adot_otlp_endpoint" {
  name        = "${local.ssm_prefix}/otel/otlp_endpoint"
  type        = "String"
  value       = local.adot_otlp_endpoint
  description = "In-cluster OTLP gRPC endpoint for application instrumentation (port 4317)"
  tags        = local.common_tags
  overwrite   = true
}

resource "aws_ssm_parameter" "adot_otlp_http_endpoint" {
  name        = "${local.ssm_prefix}/otel/otlp_http_endpoint"
  type        = "String"
  value       = replace(local.adot_otlp_endpoint, "4317", "4318")
  description = "In-cluster OTLP HTTP endpoint for application instrumentation (port 4318)"
  tags        = local.common_tags
  overwrite   = true
}

resource "aws_ssm_parameter" "cloudwatch_metric_namespace" {
  name        = "${local.ssm_prefix}/otel/cloudwatch_metric_namespace"
  type        = "String"
  value       = var.cloudwatch_metric_namespace
  description = "CloudWatch metric namespace used for RIAI audit consumer custom metrics"
  tags        = local.common_tags
  overwrite   = true
}

resource "aws_ssm_parameter" "sns_topic_arn" {
  name        = "${local.ssm_prefix}/otel/sns_topic_arn"
  type        = "String"
  value       = aws_sns_topic.audit_consumer_alerts.arn
  description = "SNS topic ARN for audit consumer alerts"
  tags        = local.common_tags
  overwrite   = true
}
