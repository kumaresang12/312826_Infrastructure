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
# Matches log lines containing psycopg2.OperationalError — raised by psycopg2
# on any connection failure (timeout, refused, auth error, pool exhaustion).
# Pattern is a plain-text substring match compatible with both JSON-structured
# and plain-text Python logs without relying on field-positional syntax.
# Emits PgConnectionErrors into the CloudWatch metric namespace; the
# pg_connection_errors alarm references this metric.
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "pg_connection_errors" {
  for_each = local.pg_consumers

  name           = "riai-${var.environment_name}-pg-conn-errors-${each.value}"
  log_group_name = aws_cloudwatch_log_group.application_logs.name

  # Substring match: any log line containing psycopg2.OperationalError.
  # CloudWatch plain-text filters do not support duplicate '...' fields;
  # a bare string is the safest cross-format pattern.
  pattern = "psycopg2.OperationalError"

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

# ---------------------------------------------------------------------------
# State migration: remove stale entries created when pg_consumers was briefly
# changed to a map keyed by consumer group name. The AWS resources were never
# successfully created (the apply failed), so destroy = false.
# ---------------------------------------------------------------------------
removed {
  from = aws_cloudwatch_log_metric_filter.pg_connection_errors["audit-events-consumer-group"]
  lifecycle { destroy = false }
}

removed {
  from = aws_cloudwatch_log_metric_filter.pg_connection_errors["decision-audit-consumer-group"]
  lifecycle { destroy = false }
}
