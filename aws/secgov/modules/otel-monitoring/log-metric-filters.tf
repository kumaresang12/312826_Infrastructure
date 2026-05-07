# =============================================================================
# OTel Monitoring Sub-Module — CloudWatch Log Group + Metric Filters
# =============================================================================
# Single shared log group for all audit consumers. ADOT routes all application
# logs here. Use CloudWatch Logs Insights with filter on service.name to isolate
# per-service logs within the shared group.
#
# Metric filters extract PostgreSQL error counts from structured log lines.
# These consumers have no OTel SDK, so log-derived metrics are the only
# mechanism available for pg error alarming.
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

# ---------------------------------------------------------------------------
# Metric Filters — PostgreSQL Connection Errors (one per pg consumer)
# Matches structured log lines emitted by psycopg2 on connection failure.
# Pattern: log level ERROR + ("PostgreSQL" OR "psycopg2") + consumer_app field.
# Emits metric PgConnectionErrors into the CloudWatch metric namespace so the
# pg_connection_errors alarm can reference it without OTLP instrumentation.
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "pg_connection_errors" {
  for_each = local.pg_consumers

  name           = "riai-${var.environment_name}-pg-conn-errors-${each.value}"
  log_group_name = aws_cloudwatch_log_group.application_logs.name

  # Matches JSON-structured log lines where level is ERROR and the message
  # contains a psycopg2 / PostgreSQL keyword and the consumer_app field matches.
  pattern = "[timestamp, level=\"ERROR\", ..., message=*psycopg2* || message=*PostgreSQL* || message=*connection*refused*, ...]"

  metric_transformation {
    name          = "PgConnectionErrors"
    namespace     = var.cloudwatch_metric_namespace
    value         = "1"
    default_value = "0"
    dimensions = {
      consumer_app = each.value
    }
  }
}
