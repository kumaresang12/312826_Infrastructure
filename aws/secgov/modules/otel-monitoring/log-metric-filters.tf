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

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# ---------------------------------------------------------------------------
# Metric Filters — PostgreSQL Connection Errors (one per pg consumer)
# Matches JSON-structured log lines where the message contains a psycopg2
# error keyword. JSON filter syntax (starting with '{') is required by
# CloudWatch when dimensions are specified — plain-text patterns reject dimensions.
# For non-JSON log lines the filter simply does not match (alarm stays notBreaching).
# Emits PgConnectionErrors into the CloudWatch metric namespace; the
# pg_connection_errors alarm references this metric.
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "pg_connection_errors" {
  for_each = local.pg_consumers

  name           = "riai-${var.environment_name}-pg-conn-errors-${each.value}"
  log_group_name = aws_cloudwatch_log_group.application_logs.name

  # JSON filter pattern required by CloudWatch.
  # Matches any structured log record whose message contains a psycopg2 keyword.
  # Note: CloudWatch filter syntax does not support bracket notation ($['field.name'])
  # so we cannot scope by service.name (an OTel dotted attribute). Each filter
  # emits a uniquely-named metric (PgConnectionErrors_<consumer>) so attribution
  # is preserved at the metric level rather than via a filter predicate.
  pattern = "{ $.message = \"*psycopg2*\" }"

  metric_transformation {
    # Metric name encodes the consumer so each filter maps to a unique metric.
    # CloudWatch dimension values must be $.fieldName selectors — static strings
    # are rejected. Using per-consumer metric names avoids dimensions entirely.
    name          = "PgConnectionErrors_${replace(each.value, "-", "_")}"
    namespace     = var.cloudwatch_metric_namespace
    value         = "1"
    default_value = "0"
  }
}

