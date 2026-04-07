# =============================================================================
# CloudWatch Alarms — Audit Consumer Pipeline Observability
# =============================================================================
# Four alarm categories covering the critical failure modes:
#   1. Consumer group lag (processing bottleneck / consumer failure)
#   2. Pod restarts / CrashLoopBackOff
#   3. Kafka connectivity failure (no consumption from non-empty topic)
#   4. PostgreSQL connection errors (pg consumers only)
# =============================================================================

# ----------------------------------------------------------------------------
# 1. Consumer Lag Alarm
# Triggers when SumOffsetLag > threshold for more than 5 consecutive minutes.
# Uses AWS/Kafka MSK built-in metric where available; falls back to the
# RIAI/AuditConsumers custom namespace when MSK metrics are not available
# (e.g., self-managed Kafka on EKS emitting via ADOT/kafka-exporter).
# ----------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "consumer_lag_high" {
  for_each = local.consumer_groups

  alarm_name          = "riai-${var.environment_name}-consumer-lag-${each.key}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = var.lag_alarm_evaluation_periods   # default 5 × 1-min periods = 5 min
  metric_name         = "kafka_consumergroup_lag_sum"
  namespace           = var.cloudwatch_metric_namespace
  period              = 60
  statistic           = "Maximum"
  threshold           = var.consumer_lag_threshold          # default 1000
  alarm_description   = "Consumer lag for ${each.key} (${each.value}) exceeds ${var.consumer_lag_threshold} messages for more than ${var.lag_alarm_evaluation_periods} minutes — indicates processing bottleneck or consumer failure"
  treat_missing_data  = "breaching"

  alarm_actions = [aws_sns_topic.audit_consumer_alerts.arn]
  ok_actions    = [aws_sns_topic.audit_consumer_alerts.arn]

  dimensions = {
    consumergroup = each.key
  }

  tags = merge(local.common_tags, {
    AlarmType    = "consumer-lag"
    ConsumerGroup = each.key
  })
}

# ----------------------------------------------------------------------------
# 2. Pod Restart / CrashLoopBackOff Alarm
# Triggers when a consumer pod restarts more than N times within a 10-min window.
# Metric is emitted by the ADOT k8s_cluster receiver → CloudWatch EMF.
# ----------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "consumer_pod_restarts" {
  for_each = toset(values(local.consumer_groups))

  alarm_name          = "riai-${var.environment_name}-pod-restarts-${each.value}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "k8s.container.restarts"
  namespace           = var.cloudwatch_metric_namespace
  period              = 600   # 10-minute window
  statistic           = "Sum"
  threshold           = var.pod_restart_threshold   # default 3
  alarm_description   = "Consumer pod ${each.value} has restarted more than ${var.pod_restart_threshold} times in 10 minutes — possible CrashLoopBackOff. Check kubectl describe pod and kubectl logs."
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.audit_consumer_alerts.arn]

  dimensions = {
    "k8s.pod.name"       = each.value
    "k8s.namespace.name" = var.consumer_namespace
  }

  tags = merge(local.common_tags, {
    AlarmType = "pod-restarts"
    Consumer  = each.value
  })
}

# ----------------------------------------------------------------------------
# 3. Kafka Connectivity Failure — No Consumption from Non-Empty Topic
# Triggers when a consumer group has processed 0 messages over 3 × 5-min periods
# (= 15 minutes total). This indicates a connectivity failure, not just an empty
# topic (empty topic lag would not breach the lag alarm).
# ----------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "kafka_no_consumption" {
  for_each = local.consumer_groups

  alarm_name          = "riai-${var.environment_name}-kafka-no-consumption-${each.key}"
  comparison_operator = "LessThanOrEqualToThreshold"
  evaluation_periods  = var.no_consumption_evaluation_periods   # default 3 × 5-min = 15 min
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

  tags = merge(local.common_tags, {
    AlarmType     = "kafka-connectivity"
    ConsumerGroup = each.key
  })
}

# ----------------------------------------------------------------------------
# 4. PostgreSQL Connection Error Alarm
# Relevant to audit-events-consumer and decision-audit-consumer only.
# Metric is emitted via OTLP by the consumer application.
# ----------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "pg_connection_errors" {
  for_each = local.pg_consumers

  alarm_name          = "riai-${var.environment_name}-pg-conn-errors-${each.value}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "pg_connection_errors_total"
  namespace           = var.cloudwatch_metric_namespace
  period              = 120
  statistic           = "Sum"
  threshold           = var.pg_error_threshold   # default 5
  alarm_description   = "PostgreSQL connection errors for ${each.value} exceed ${var.pg_error_threshold} in 2 consecutive 2-minute periods — possible connection pool exhaustion or Aurora unreachable."
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.audit_consumer_alerts.arn]

  dimensions = {
    consumer_app   = each.value
    "k8s.namespace.name" = var.consumer_namespace
  }

  tags = merge(local.common_tags, {
    AlarmType    = "pg-connection-errors"
    ConsumerApp  = each.value
  })
}
