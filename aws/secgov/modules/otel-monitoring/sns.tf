# =============================================================================
# OTel Monitoring Sub-Module — SNS Topic for Audit Consumer Alerts
# =============================================================================

data "aws_caller_identity" "sns" {}

# -----------------------------------------------------------------------------
# Customer-Managed KMS Key for SNS Encryption
# A CMK is required (instead of the AWS-managed alias/aws/sns) so that the
# CloudWatch Alarms service principal can be granted explicit kms:GenerateDataKey
# and kms:Decrypt permissions — AWS-managed keys do not support custom key
# policies and therefore block CloudWatch from publishing to encrypted topics.
# -----------------------------------------------------------------------------
resource "aws_kms_key" "sns_alerts" {
  description             = "CMK for riai-${var.environment_name} audit consumer alert SNS topic"
  deletion_window_in_days = 7
  enable_key_rotation     = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Full key admin rights for the owning account (required).
        Sid    = "AllowRootAccountFullControl"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.sns.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        # CloudWatch must encrypt the message payload before publishing to SNS.
        # Also needs kms:Decrypt to read back the envelope key on re-publish.
        Sid    = "AllowCloudWatchEncrypt"
        Effect = "Allow"
        Principal = {
          Service = "cloudwatch.amazonaws.com"
        }
        Action = [
          "kms:GenerateDataKey*",
          "kms:Decrypt"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.sns.account_id
          }
        }
      },
      {
        # CloudWatch Logs service also needs access to encrypt log events.
        Sid    = "AllowCloudWatchLogsEncrypt"
        Effect = "Allow"
        Principal = {
          Service = "logs.amazonaws.com"
        }
        Action = [
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:DescribeKey"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.sns.account_id
          }
        }
      },
      {
        # SNS needs to decrypt the data key when delivering messages.
        Sid    = "AllowSNSDecrypt"
        Effect = "Allow"
        Principal = {
          Service = "sns.amazonaws.com"
        }
        Action = [
          "kms:GenerateDataKey",
          "kms:Decrypt"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.sns.account_id
          }
        }
      }
    ]
  })

  tags = merge(var.tags, {
    Name = "riai-${var.environment_name}-sns-alerts-key"
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_kms_alias" "sns_alerts" {
  name          = "alias/riai-${var.environment_name}-sns-alerts"
  target_key_id = aws_kms_key.sns_alerts.key_id
}

# -----------------------------------------------------------------------------
# SNS Topic — encrypted with the CMK above
# -----------------------------------------------------------------------------
resource "aws_sns_topic" "audit_consumer_alerts" {
  name              = "riai-${var.environment_name}-audit-consumer-alerts"
  kms_master_key_id = aws_kms_key.sns_alerts.arn

  tags = merge(var.tags, {
    Name = "riai-${var.environment_name}-audit-consumer-alerts"
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_sns_topic_subscription" "alert_email" {
  count = var.alert_email != "" ? 1 : 0

  topic_arn = aws_sns_topic.audit_consumer_alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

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
