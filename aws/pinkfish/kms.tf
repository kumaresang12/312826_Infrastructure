locals {
  infrastructure_kms_key_arn = var.enable_kms ? aws_kms_key.infrastructure[0].arn : null
  logs_kms_key_arn           = var.enable_kms ? aws_kms_key.logs[0].arn : null
}

resource "aws_kms_key" "infrastructure" {
  count = var.enable_kms ? 1 : 0

  description             = "Pinkfish infrastructure encryption key"
  deletion_window_in_days = var.kms_deletion_window_days
  enable_key_rotation     = true
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "EnableAccountIAM"
      Effect    = "Allow"
      Principal = { AWS = "arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:root" }
      Action    = "kms:*"
      Resource  = "*"
    }]
  })
}

resource "aws_kms_alias" "infrastructure" {
  count = var.enable_kms ? 1 : 0

  name          = "alias/${local.resource_prefix}pinkfish"
  target_key_id = aws_kms_key.infrastructure[0].key_id
}

resource "aws_kms_key" "logs" {
  count = var.enable_kms ? 1 : 0

  description             = "Pinkfish CloudWatch Logs encryption key"
  deletion_window_in_days = var.kms_deletion_window_days
  enable_key_rotation     = true
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "EnableAccountIAM"
        Effect    = "Allow"
        Principal = { AWS = "arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "AllowCloudWatchLogs"
        Effect    = "Allow"
        Principal = { Service = "logs.${var.aws_region}.amazonaws.com" }
        Action = [
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:DescribeKey"
        ]
        Resource = "*"
        Condition = {
          ArnLike = {
            "kms:EncryptionContext:aws:logs:arn" = "arn:${data.aws_partition.current.partition}:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:*"
          }
        }
      }
    ]
  })
}

resource "aws_kms_alias" "logs" {
  count = var.enable_kms ? 1 : 0

  name          = "alias/${local.resource_prefix}pinkfish-logs"
  target_key_id = aws_kms_key.logs[0].key_id
}
