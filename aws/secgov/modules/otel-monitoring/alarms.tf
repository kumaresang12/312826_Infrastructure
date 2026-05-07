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
# Triggers when SumOffsetLag > threshold for more than N consecutive minutes.
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "consumer_lag_high" {
  for_each = local.consumer_groups

  alarm_name          = "riai-${var.environment_name}-consumer-lag-${each.key}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = var.lag_alarm_evaluation_periods
  metric_name         = "kafka_consumergroup_lag_sum"
  namespace           = var.cloudwatch_metric_namespace
  period              = 60
  statistic           = "Maximum"
  threshold           = var.consumer_lag_threshold
  alarm_description   = "Consumer lag for ${each.key} (${each.value}) exceeds ${var.consumer_lag_threshold} messages for more than ${var.lag_alarm_evaluation_periods} minutes — indicates processing bottleneck or consumer failure"
  treat_missing_data  = "breaching"

  alarm_actions = [aws_sns_topic.audit_consumer_alerts.arn]
  ok_actions    = [aws_sns_topic.audit_consumer_alerts.arn]

  dimensions = {
    consumergroup = each.key
  }

  tags = merge(var.tags, {
    AlarmType     = "consumer-lag"
    ConsumerGroup = each.key
  })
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
  for_each = local.consumer_groups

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
}

# ---------------------------------------------------------------------------
# 3. Kafka Connectivity Failure — No Consumption from Non-Empty Topic
# Triggers when a consumer group has processed 0 messages over N × 5-min periods.
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "kafka_no_consumption" {
  for_each = local.consumer_groups

  alarm_name          = "riai-${var.environment_name}-kafka-no-consumption-${each.key}"
  comparison_operator = "LessThanOrEqualToThreshold"
  evaluation_periods  = var.no_consumption_evaluation_periods
  metric_name         = "messages_consumed_per_minute"
  namespace           = var.cloudwatch_metric_namespace
  period              = 300
  statistic           = "Sum"
  threshold           = 0
  alarm_description   = "No messages consumed by ${each.key} (${each.value}) in ${var.no_consumption_evaluation_periods * 5} minutes — possible Kafka connectivity failure or consumer crash."
  treat_missing_data  = "breaching"

  alarm_actions = [aws_sns_topic.audit_consumer_alerts.arn]
  ok_actions    = [aws_sns_topic.audit_consumer_alerts.arn]

  dimensions = {
    consumer_group = each.key
    consumer_app   = each.value
  }

  tags = merge(var.tags, {
    AlarmType     = "kafka-connectivity"
    ConsumerGroup = each.key
  })
}

# ---------------------------------------------------------------------------
# State migration: remove stale alarm entries created when pg_consumers was
# briefly changed to a map keyed by consumer group name. The AWS alarms were
# never successfully created (the apply failed), so destroy = false.
# ---------------------------------------------------------------------------
removed {
  from = aws_cloudwatch_metric_alarm.pg_connection_errors["audit-events-consumer-group"]
  lifecycle { destroy = false }
}

removed {
  from = aws_cloudwatch_metric_alarm.pg_connection_errors["decision-audit-consumer-group"]
  lifecycle { destroy = false }
}

# ---------------------------------------------------------------------------
# 4. PostgreSQL Connection Error Alarm
# Relevant to audit-events-consumer and decision-audit-consumer only.
# These consumers have no OTel SDK; the metric is derived from a CloudWatch
# log metric filter (see log-metric-filters.tf) that counts structured ERROR
# lines containing "psycopg2.OperationalError" from the shared application
# log group. One filter per consumer, scoped by consumer_app dimension.
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "pg_connection_errors" {
  for_each = local.pg_consumers

  alarm_name          = "riai-${var.environment_name}-pg-conn-errors-${each.value}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "PgConnectionErrors"
  namespace           = var.cloudwatch_metric_namespace
  period              = 120
  statistic           = "Sum"
  threshold           = var.pg_error_threshold
  alarm_description   = "PostgreSQL connection errors for ${each.value} (ns: ${local.consumer_namespaces[each.value]}) exceed ${var.pg_error_threshold} in 2 consecutive 2-minute periods — possible connection pool exhaustion or Aurora unreachable."
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.audit_consumer_alerts.arn]

  dimensions = {
    consumer_app = each.value
  }

  tags = merge(var.tags, {
    AlarmType   = "pg-connection-errors"
    ConsumerApp = each.value
    Namespace   = local.consumer_namespaces[each.value]
  })
}
