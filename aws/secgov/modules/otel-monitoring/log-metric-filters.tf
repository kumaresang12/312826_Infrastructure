# =============================================================================
# OTel Monitoring Sub-Module — CloudWatch Log Group
# =============================================================================
# Single shared log group for all services. ADOT routes all application logs
# here. Use CloudWatch Logs Insights with filter on service.name to isolate
# per-service logs within the shared group.
# =============================================================================

resource "aws_cloudwatch_log_group" "application_logs" {
  name              = "${var.consumer_log_group_prefix}/application-logs"
  retention_in_days = var.log_retention_days

  tags = merge(var.tags, {
    Name = "${var.consumer_log_group_prefix}/application-logs"
  })
}
