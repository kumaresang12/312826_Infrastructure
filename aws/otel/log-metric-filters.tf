# =============================================================================
# CloudWatch Logs Metric Filters
# =============================================================================
# Extract error counts from structured application logs routed to CloudWatch
# Logs by the ADOT Collector. Each consumer gets its own log group and
# metric filter so alarms can be scoped per consumer.
#
# Log groups are created lazily (they appear once the ADOT collector starts
# routing logs). We reference them by name; they will be created if missing.
# =============================================================================

# ----------------------------------------------------------------------------
# Log Groups — one per consumer
# Pre-create so metric filters can be attached before the first log arrives.
# ----------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "consumer_logs" {
  for_each = local.consumer_log_groups

  name              = each.value
  retention_in_days = var.log_retention_days

  tags = merge(local.common_tags, {
    Consumer = each.key
  })
}

# ----------------------------------------------------------------------------
# Metric Filter — ERROR log lines per consumer
# Matches any line containing "ERROR" at the Python logging level.
# Emits to the RIAI/AuditConsumers/Logs namespace so the dashboard can
# graph error rate independently of OTLP metrics.
# ----------------------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "error_count" {
  for_each = local.consumer_log_groups

  name           = "riai-${var.environment_name}-${each.key}-error-count"
  log_group_name = aws_cloudwatch_log_group.consumer_logs[each.key].name
  pattern        = "[timestamp, level=\"ERROR\", ...]"

  metric_transformation {
    name          = "ErrorCount"
    namespace     = "${var.cloudwatch_metric_namespace}/Logs"
    value         = "1"
    default_value = "0"
    unit          = "Count"

    dimensions = {
      ConsumerApp = replace(each.key, "_", "-")
    }
  }
}

# ----------------------------------------------------------------------------
# Metric Filter — WARNING log lines per consumer (optional lower-severity view)
# ----------------------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "warning_count" {
  for_each = local.consumer_log_groups

  name           = "riai-${var.environment_name}-${each.key}-warning-count"
  log_group_name = aws_cloudwatch_log_group.consumer_logs[each.key].name
  pattern        = "[timestamp, level=\"WARNING\", ...]"

  metric_transformation {
    name          = "WarningCount"
    namespace     = "${var.cloudwatch_metric_namespace}/Logs"
    value         = "1"
    default_value = "0"
    unit          = "Count"

    dimensions = {
      ConsumerApp = replace(each.key, "_", "-")
    }
  }
}

# ----------------------------------------------------------------------------
# Metric Filter — Kafka consumer poll errors (OTLP log format)
# Matches structured JSON logs emitted by the consumer applications.
# Example log line: {"level":"ERROR","event":"kafka_poll_failed","consumer_group":"..."}
# ----------------------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "kafka_poll_errors" {
  for_each = local.consumer_log_groups

  name           = "riai-${var.environment_name}-${each.key}-kafka-poll-errors"
  log_group_name = aws_cloudwatch_log_group.consumer_logs[each.key].name
  pattern        = "{ $.event = \"kafka_poll_failed\" }"

  metric_transformation {
    name          = "KafkaPollErrors"
    namespace     = "${var.cloudwatch_metric_namespace}/Logs"
    value         = "1"
    default_value = "0"
    unit          = "Count"

    dimensions = {
      ConsumerApp = replace(each.key, "_", "-")
    }
  }
}
