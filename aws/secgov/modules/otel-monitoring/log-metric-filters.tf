# =============================================================================
# OTel Monitoring Sub-Module — CloudWatch Log Group
# =============================================================================
# Single shared log group for all services. ADOT routes all application logs
# here. Use CloudWatch Logs Insights with filter on service.name to isolate
# per-service logs within the shared group.
# =============================================================================

resource "aws_cloudwatch_log_group" "application_logs" {
  name              = "${var.consumer_log_group_prefix}/application-logs"
  # Checkov CKV_AWS_66 — retain logs for at least 1 year.
  retention_in_days = max(var.log_retention_days, 365)
  # Checkov CKV_AWS_158 — encrypt log group with a customer-managed KMS key.
  # Re-use the CMK already created for the SNS topic in this module.
  kms_key_id        = aws_kms_key.sns_alerts.arn

  tags = merge(var.tags, {
    Name = "${var.consumer_log_group_prefix}/application-logs"
  })
}
