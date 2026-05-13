# =============================================================================
# OTel Monitoring Sub-Module — CloudWatch Alarms
# =============================================================================
# Four alarm categories covering the critical failure modes for the three
# audit consumer applications:
#   1. Consumer group lag (processing bottleneck / consumer failure)
#   2. Pod restarts / CrashLoopBackOff
#   3. Kafka connectivity failure (no consumption from non-empty topic)
#   4. PostgreSQL connection errors (pg consumers only)
# =============================================================================

# ---------------------------------------------------------------------------
# 1. Consumer Lag Alarm
# Uses CloudWatch Metric Insights (SELECT MAX) to aggregate across ALL dimension
# combinations ADOT publishes — required because without metric_declarations the
# awsemf exporter adds ephemeral pod/node dimensions that break exact matching.
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "consumer_lag_high" {
  for_each = local.consumer_groups

  alarm_name          = "riai-${var.environment_name}-consumer-lag-${each.key}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = var.lag_alarm_evaluation_periods
  threshold           = var.consumer_lag_threshold
  alarm_description   = "Consumer lag for ${each.key} (${each.value}) exceeds ${var.consumer_lag_threshold} messages for more than ${var.lag_alarm_evaluation_periods} minutes — indicates processing bottleneck or consumer failure"
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.audit_consumer_alerts.arn]
  ok_actions    = [aws_sns_topic.audit_consumer_alerts.arn]

  # Metric Insights query aggregates across all dimension combinations so the
  # alarm works regardless of how many extra dimensions ADOT adds at runtime.
  metric_query {
    id          = "lag"
    period      = 60
    return_data = true
    expression  = "SELECT MAX(kafka_consumergroup_lag_sum) FROM \"${var.cloudwatch_metric_namespace}\" WHERE consumergroup = '${each.key}'"
    label       = each.key
  }

  tags = merge(var.tags, {
    AlarmType     = "consumer-lag"
    ConsumerGroup = each.key
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# ---------------------------------------------------------------------------
# 2. Pod Restart / CrashLoopBackOff Alarm
# Each consumer runs in its own namespace; dimensions must match per-consumer.
# The metric is scraped from kube-state-metrics by the ADOT k8s_cluster receiver.
# Dimension "pod" matches the deployment name prefix used by kube-state-metrics
# (kube_pod_container_status_restarts_total labels pod by full pod name; the
# alarm uses a missing-data=notBreaching strategy so sporadic pod-name churn
# during rollouts does not false-alarm).
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "consumer_pod_restarts" {
  # toset(values(...)) keeps the app name as the state key (stable across refactors)
  # rather than the consumer group name, avoiding destroy/recreate on key changes.
  for_each = toset(values(local.consumer_groups))

  alarm_name          = "riai-${var.environment_name}-pod-restarts-${each.value}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "kube_pod_container_status_restarts_total"
  namespace           = var.cloudwatch_metric_namespace
  period              = 600
  statistic           = "Sum"
  threshold           = var.pod_restart_threshold
  alarm_description   = "Consumer pod ${each.value} (ns: ${local.consumer_namespaces[each.value]}) has restarted more than ${var.pod_restart_threshold} times in 10 minutes — possible CrashLoopBackOff."
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.audit_consumer_alerts.arn]

  dimensions = {
    "pod"       = each.value
    "namespace" = local.consumer_namespaces[each.value]
  }

  tags = merge(var.tags, {
    AlarmType = "pod-restarts"
    Consumer  = each.value
    Namespace = local.consumer_namespaces[each.value]
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# ---------------------------------------------------------------------------
# 5. Security API Pod Restart / CrashLoopBackOff Alarm
# Separate resource because security-api is not an audit consumer group;
# the deployment name used by kube-state-metrics is "security-api".
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "security_api_pod_restarts" {
  alarm_name          = "riai-${var.environment_name}-pod-restarts-security-api"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "kube_pod_container_status_restarts_total"
  namespace           = var.cloudwatch_metric_namespace
  period              = 600
  statistic           = "Sum"
  threshold           = var.pod_restart_threshold
  alarm_description   = "Security API pod (ns: ${var.security_api_namespace}) has restarted more than ${var.pod_restart_threshold} times in 10 minutes — possible CrashLoopBackOff."
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.audit_consumer_alerts.arn]

  dimensions = {
    "pod"       = "security-api"
    "namespace" = var.security_api_namespace
  }

  tags = merge(var.tags, {
    AlarmType = "pod-restarts"
    App       = "security-api"
    Namespace = var.security_api_namespace
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# ---------------------------------------------------------------------------
# 3. Kafka Connectivity — Consumer Lag Growing (proxy for stalled consumer)
# messages_consumed_per_minute is not emitted (uninstrumented consumers).
# Proxy: SUM lag > low threshold for N consecutive 5-min periods means the
# consumer has fallen behind and is not draining. Uses Metric Insights to
# aggregate across all ADOT-published dimension combinations.
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "kafka_no_consumption" {
  for_each = local.consumer_groups

  alarm_name          = "riai-${var.environment_name}-kafka-no-consumption-${each.key}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = var.no_consumption_evaluation_periods
  threshold           = var.consumer_lag_threshold
  alarm_description   = "Consumer group ${each.key} (${each.value}) has sustained lag above ${var.consumer_lag_threshold} for ${var.no_consumption_evaluation_periods * 5} minutes — consumer may be stalled or disconnected from Kafka."
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.audit_consumer_alerts.arn]
  ok_actions    = [aws_sns_topic.audit_consumer_alerts.arn]

  metric_query {
    id          = "lag"
    period      = 300
    return_data = true
    expression  = "SELECT SUM(kafka_consumergroup_lag_sum) FROM \"${var.cloudwatch_metric_namespace}\" WHERE consumergroup = '${each.key}'"
    label       = each.key
  }

  tags = merge(var.tags, {
    AlarmType     = "kafka-stalled"
    ConsumerGroup = each.key
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# ---------------------------------------------------------------------------
# 4. PostgreSQL Connection Error Alarm
# Relevant to audit-events-consumer and decision-audit-consumer only.
# These consumers have no OTel SDK; the metric is derived from a CloudWatch
# log metric filter (see log-metric-filters.tf) that counts structured log
# lines containing psycopg2 errors. Each consumer gets a unique metric name
# (no dimensions — CloudWatch rejects static strings as dimension selectors).
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "pg_connection_errors" {
  for_each = local.pg_consumers

  alarm_name          = "riai-${var.environment_name}-pg-conn-errors-${each.value}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "PgConnectionErrors_${replace(each.value, "-", "_")}"
  namespace           = var.cloudwatch_metric_namespace
  period              = 120
  statistic           = "Sum"
  threshold           = var.pg_error_threshold
  alarm_description   = "PostgreSQL connection errors for ${each.value} (ns: ${local.consumer_namespaces[each.value]}) exceed ${var.pg_error_threshold} in 2 consecutive 2-minute periods — possible connection pool exhaustion or Aurora unreachable."
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.audit_consumer_alerts.arn]

  tags = merge(var.tags, {
    AlarmType   = "pg-connection-errors"
    ConsumerApp = each.value
    Namespace   = local.consumer_namespaces[each.value]
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}
