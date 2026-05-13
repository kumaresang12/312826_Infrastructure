# =============================================================================
# Dynatrace S3 Log Forwarder
# =============================================================================
# Serverless pipeline: S3 (ALB logs) → EventBridge → SQS → Lambda → Dynatrace
# Based on: https://github.com/dynatrace-oss/dynatrace-aws-s3-log-forwarder
# =============================================================================

data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

locals {
  name_prefix         = "${var.environment_name}-${lower(var.client_id)}"
  function_name       = "${local.name_prefix}-dt-s3-log-fwd"
  forwarder_image_uri = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${data.aws_region.current.name}.amazonaws.com/dynatrace-aws-s3-log-forwarder:${var.forwarder_image_tag}"
}

# -----------------------------------------------------------------------------
# SSM Parameter - Dynatrace Log Ingest Token
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "dynatrace_log_ingest_token" {
  name        = "/dynatrace/s3-log-forwarder/${local.function_name}/api-key"
  type        = "SecureString"
  value       = var.dynatrace_log_ingest_token
  description = "Dynatrace API token for S3 log forwarder (logs.ingest scope)"

  tags = var.tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# -----------------------------------------------------------------------------
# SQS Queues
# -----------------------------------------------------------------------------
resource "aws_sqs_queue" "dlq" {
  name                      = "${local.function_name}-dlq"
  message_retention_seconds = 86400

  tags = var.tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_sqs_queue" "notifications" {
  name                       = "${local.function_name}-queue"
  visibility_timeout_seconds = 420
  message_retention_seconds  = 43200
  receive_wait_time_seconds  = 20

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = 2
  })

  tags = var.tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_sqs_queue_policy" "allow_eventbridge" {
  queue_url = aws_sqs_queue.notifications.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowEventBridgeSend"
      Effect    = "Allow"
      Principal = { Service = "events.amazonaws.com" }
      Action    = "sqs:SendMessage"
      Resource  = aws_sqs_queue.notifications.arn
      Condition = {
        ArnEquals = {
          "aws:SourceArn" = aws_cloudwatch_event_rule.s3_object_created.arn
        }
      }
    }]
  })
}

# -----------------------------------------------------------------------------
# EventBridge Rule - S3 Object Created
# -----------------------------------------------------------------------------
resource "aws_cloudwatch_event_rule" "s3_object_created" {
  name        = "${local.function_name}-s3-notify"
  description = "Route ALB access log S3 Object Created events to Dynatrace forwarder"

  event_pattern = jsonencode({
    source      = ["aws.s3"]
    detail-type = ["Object Created"]
    detail = {
      bucket = { name = [var.alb_logs_bucket_name] }
    }
  })

  tags = var.tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_cloudwatch_event_target" "sqs" {
  rule = aws_cloudwatch_event_rule.s3_object_created.name
  arn  = aws_sqs_queue.notifications.arn
}

# -----------------------------------------------------------------------------
# IAM Role for Lambda
# -----------------------------------------------------------------------------
resource "aws_iam_role" "lambda" {
  name = "${local.function_name}-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = var.tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_iam_role_policy" "lambda" {
  name = "${local.function_name}-policy"
  role = aws_iam_role.lambda.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "SQSAccess"
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes",
          "sqs:GetQueueUrl"
        ]
        Resource = aws_sqs_queue.notifications.arn
      },
      {
        Sid      = "S3ReadAccess"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:GetObjectVersion"]
        Resource = "${var.alb_logs_bucket_arn}/*"
      },
      {
        Sid      = "SSMReadAccess"
        Effect   = "Allow"
        Action   = ["ssm:GetParameter"]
        Resource = aws_ssm_parameter.dynatrace_log_ingest_token.arn
      },
      {
        Sid      = "KMSDecryptSSM"
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = "*"
        Condition = {
          StringEquals = {
            "kms:ViaService" = "ssm.${data.aws_region.current.name}.amazonaws.com"
          }
        }
      },
      {
        Sid    = "CloudWatchLogs"
        Effect = "Allow"
        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "${aws_cloudwatch_log_group.lambda.arn}:*"
      }
    ]
  })
}

# -----------------------------------------------------------------------------
# CloudWatch Log Group
# -----------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "lambda" {
  name              = "/aws/lambda/${local.function_name}"
  retention_in_days = var.log_retention_days

  tags = var.tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# -----------------------------------------------------------------------------
# ECR Repository Policy - Allow Lambda to pull the image
# -----------------------------------------------------------------------------
# NOTE: aws_ecr_repository_policy manages the ENTIRE repo policy. This repo is
# not created by Terraform in this codebase. If cross-account or other statements
# are needed, they must be consolidated into this single policy document.
resource "aws_ecr_repository_policy" "lambda_access" {
  repository = "dynatrace-aws-s3-log-forwarder"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowLambdaPull"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action = [
        "ecr:BatchGetImage",
        "ecr:BatchCheckLayerAvailability",
        "ecr:GetDownloadUrlForLayer"
      ]
      Condition = {
        ArnLike = {
          "aws:sourceArn" = "arn:aws:lambda:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:function:*-riai-*"
        }
      }
    }]
  })
}

# -----------------------------------------------------------------------------
# Lambda Function
# -----------------------------------------------------------------------------
resource "aws_lambda_function" "forwarder" {
  function_name = local.function_name
  role          = aws_iam_role.lambda.arn
  package_type  = "Image"
  image_uri     = local.forwarder_image_uri
  memory_size   = var.memory_size
  timeout       = 300
  architectures = ["x86_64"]

  reserved_concurrent_executions = var.max_concurrency

  environment {
    variables = {
      DYNATRACE_1_ENV_URL                     = var.dynatrace_api_url
      DYNATRACE_1_API_KEY_PARAM               = aws_ssm_parameter.dynatrace_log_ingest_token.name
      LOGGING_LEVEL                           = "INFO"
      VERIFY_DT_SSL_CERT                      = "true"
      DEPLOYMENT_NAME                         = local.function_name
      LOG_FORWARDER_CONFIGURATION_LOCATION    = "local"
      DYNATRACE_LOG_INGEST_CONTENT_MAX_LENGTH = "65536"
    }
  }

  depends_on = [aws_cloudwatch_log_group.lambda, aws_ecr_repository_policy.lambda_access]

  tags = var.tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# -----------------------------------------------------------------------------
# Lambda Event Source Mapping (SQS → Lambda)
# -----------------------------------------------------------------------------
resource "aws_lambda_event_source_mapping" "sqs" {
  event_source_arn                   = aws_sqs_queue.notifications.arn
  function_name                      = aws_lambda_function.forwarder.arn
  batch_size                         = 4
  maximum_batching_window_in_seconds = 20
  enabled                            = true

  scaling_config {
    maximum_concurrency = var.max_concurrency
  }

  function_response_types = ["ReportBatchItemFailures"]
}
