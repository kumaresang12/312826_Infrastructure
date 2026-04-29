# =============================================================================
# OTel Monitoring Sub-Module — SNS Topic for Audit Consumer Alerts
# =============================================================================

resource "aws_sns_topic" "audit_consumer_alerts" {
  name              = "riai-${var.environment_name}-audit-consumer-alerts"
  kms_master_key_id = "alias/aws/sns"

  tags = merge(var.tags, {
    Name = "riai-${var.environment_name}-audit-consumer-alerts"
  })
}

resource "aws_sns_topic_subscription" "alert_email" {
  count = var.alert_email != "" ? 1 : 0

  topic_arn = aws_sns_topic.audit_consumer_alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

data "aws_caller_identity" "sns" {}

resource "aws_sns_topic_policy" "audit_consumer_alerts" {
  arn = aws_sns_topic.audit_consumer_alerts.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowCloudWatchAlarms"
        Effect = "Allow"
        Principal = {
          Service = "cloudwatch.amazonaws.com"
        }
        Action   = "SNS:Publish"
        Resource = aws_sns_topic.audit_consumer_alerts.arn
        Condition = {
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.sns.account_id
          }
        }
      }
    ]
  })
}
