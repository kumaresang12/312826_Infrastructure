# =============================================================================
# SNS Topic — Audit Consumer Alerts
# =============================================================================
# All CloudWatch Alarms in alarms.tf publish to this topic.
# Add subscriptions manually per environment (email, PagerDuty, Slack via
# AWS Chatbot) or via a separate secrets-managed resource.
# =============================================================================

resource "aws_sns_topic" "audit_consumer_alerts" {
  name              = "riai-${var.environment_name}-audit-consumer-alerts"
  kms_master_key_id = "alias/aws/sns" # AWS-managed key — no extra cost

  tags = merge(local.common_tags, {
    Name = "riai-${var.environment_name}-audit-consumer-alerts"
  })
}

# ----------------------------------------------------------------------------
# Optional email subscription — set var.alert_email to enable
# ----------------------------------------------------------------------------
resource "aws_sns_topic_subscription" "alert_email" {
  count = var.alert_email != "" ? 1 : 0

  topic_arn = aws_sns_topic.audit_consumer_alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# ----------------------------------------------------------------------------
# SNS topic policy — allow CloudWatch to publish alarm notifications
# ----------------------------------------------------------------------------
data "aws_caller_identity" "current" {}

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
            "aws:SourceAccount" = data.aws_caller_identity.current.account_id
          }
        }
      }
    ]
  })
}
