# =============================================================================
# OTel Monitoring Sub-Module Outputs
# =============================================================================

output "adot_namespace" {
  description = "Kubernetes namespace where the ADOT Collector is deployed"
  value       = kubernetes_namespace.adot.metadata[0].name
}

output "adot_release_name" {
  description = "Helm release name for the ADOT Collector"
  value       = helm_release.adot_collector.name
}

output "adot_release_status" {
  description = "Status of the ADOT Collector Helm release"
  value       = helm_release.adot_collector.status
}

output "adot_irsa_role_arn" {
  description = "ARN of the IRSA role attached to the ADOT Collector ServiceAccount"
  value       = aws_iam_role.adot_collector.arn
}

output "adot_otlp_endpoint" {
  description = "In-cluster OTLP gRPC endpoint — set as OTEL_EXPORTER_OTLP_ENDPOINT in consumer pods"
  value       = local.adot_otlp_endpoint
}

output "sns_topic_arn" {
  description = "ARN of the SNS topic for audit consumer alerts"
  value       = aws_sns_topic.audit_consumer_alerts.arn
}

output "cloudwatch_metric_namespace" {
  description = "CloudWatch custom metric namespace for audit consumer pipeline metrics"
  value       = var.cloudwatch_metric_namespace
}

output "cloudwatch_dashboard_name" {
  description = "Name of the CloudWatch dashboard for the audit consumer pipeline"
  value       = aws_cloudwatch_dashboard.audit_consumers.dashboard_name
}

output "consumer_log_groups" {
  description = "Map of consumer name → CloudWatch Logs group name"
  value = {
    for k, v in aws_cloudwatch_log_group.consumer_logs : k => v.name
  }
}

output "alarm_arns" {
  description = "Map of all CloudWatch Alarm ARNs created by this module"
  value = merge(
    { for k, v in aws_cloudwatch_metric_alarm.consumer_lag_high : "lag_${k}" => v.arn },
    { for k, v in aws_cloudwatch_metric_alarm.consumer_pod_restarts : "restarts_${k}" => v.arn },
    { for k, v in aws_cloudwatch_metric_alarm.kafka_no_consumption : "connectivity_${k}" => v.arn },
    { for k, v in aws_cloudwatch_metric_alarm.pg_connection_errors : "pg_errors_${k}" => v.arn },
  )
}
