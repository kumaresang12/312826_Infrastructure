# =============================================================================
# CloudWatch Dashboard — Audit Consumer Pipeline
# =============================================================================
# Visualises the health of the three audit consumers:
#   - Consumer lag per group over time
#   - Messages processed per minute per consumer
#   - Error rate (from application logs via metric filters)
#   - Pod health / restart count
# =============================================================================

resource "aws_cloudwatch_dashboard" "audit_consumers" {
  dashboard_name = "riai-${var.environment_name}-audit-consumers"

  dashboard_body = jsonencode({
    widgets = [

      # -----------------------------------------------------------------------
      # Row 1: Consumer Lag per Group (one widget per group)
      # -----------------------------------------------------------------------
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 8
        height = 6
        properties = {
          title  = "Consumer Lag — domain-event-router-group"
          view   = "timeSeries"
          region = var.aws_region
          period = 60
          stat   = "Maximum"
          metrics = [
            [var.cloudwatch_metric_namespace, "kafka_consumergroup_lag_sum",
             "consumergroup", "domain-event-router-group"]
          ]
          annotations = {
            horizontal = [
              { label = "Alert threshold", value = var.consumer_lag_threshold, color = "#ff0000" }
            ]
          }
          yAxis = { left = { min = 0 } }
        }
      },
      {
        type   = "metric"
        x      = 8
        y      = 0
        width  = 8
        height = 6
        properties = {
          title  = "Consumer Lag — audit-events-consumer-group"
          view   = "timeSeries"
          region = var.aws_region
          period = 60
          stat   = "Maximum"
          metrics = [
            [var.cloudwatch_metric_namespace, "kafka_consumergroup_lag_sum",
             "consumergroup", "audit-events-consumer-group"]
          ]
          annotations = {
            horizontal = [
              { label = "Alert threshold", value = var.consumer_lag_threshold, color = "#ff0000" }
            ]
          }
          yAxis = { left = { min = 0 } }
        }
      },
      {
        type   = "metric"
        x      = 16
        y      = 0
        width  = 8
        height = 6
        properties = {
          title  = "Consumer Lag — decision-audit-consumer-group"
          view   = "timeSeries"
          region = var.aws_region
          period = 60
          stat   = "Maximum"
          metrics = [
            [var.cloudwatch_metric_namespace, "kafka_consumergroup_lag_sum",
             "consumergroup", "decision-audit-consumer-group"]
          ]
          annotations = {
            horizontal = [
              { label = "Alert threshold", value = var.consumer_lag_threshold, color = "#ff0000" }
            ]
          }
          yAxis = { left = { min = 0 } }
        }
      },

      # -----------------------------------------------------------------------
      # Row 2: Messages Processed Per Minute (all consumers on one chart)
      # -----------------------------------------------------------------------
      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 12
        height = 6
        properties = {
          title  = "Messages Processed / Min"
          view   = "timeSeries"
          region = var.aws_region
          period = 60
          stat   = "Sum"
          metrics = [
            [var.cloudwatch_metric_namespace, "messages_consumed_per_minute",
             "consumer_group", "domain-event-router-group",
             "consumer_app", "domain-event-router",
             { label = "domain-event-router", color = "#1f77b4" }],
            [var.cloudwatch_metric_namespace, "messages_consumed_per_minute",
             "consumer_group", "audit-events-consumer-group",
             "consumer_app", "audit-events-consumer",
             { label = "audit-events-consumer", color = "#ff7f0e" }],
            [var.cloudwatch_metric_namespace, "messages_consumed_per_minute",
             "consumer_group", "decision-audit-consumer-group",
             "consumer_app", "decision-audit-consumer",
             { label = "decision-audit-consumer", color = "#2ca02c" }]
          ]
          yAxis = { left = { min = 0 } }
        }
      },

      # -----------------------------------------------------------------------
      # Row 2 (right): Application Logs — link to the shared log group
      # The ErrorCount metric filter widget was removed because no
      # aws_cloudwatch_log_metric_filter resources emit that metric.
      # Use CloudWatch Logs Insights directly on the log group below.
      # -----------------------------------------------------------------------
      {
        type   = "log"
        x      = 12
        y      = 6
        width  = 12
        height = 6
        properties = {
          title   = "Application Logs"
          region  = var.aws_region
          view    = "table"
          query   = "SOURCE '${var.consumer_log_group_prefix}/application-logs' | fields @timestamp, @message | sort @timestamp desc | limit 50"
        }
      },

      # -----------------------------------------------------------------------
      # Row 3: Pod Restart Count (10-minute window, stacked bar)
      # Each consumer runs in its own namespace — dimensions are per-consumer.
      # -----------------------------------------------------------------------
      {
        type   = "metric"
        x      = 0
        y      = 12
        width  = 12
        height = 6
        properties = {
          title  = "Pod Restart Count (10-min window)"
          view   = "bar"
          region = var.aws_region
          period = 600
          stat   = "Sum"
          metrics = [
            [var.cloudwatch_metric_namespace, "kube_pod_container_status_restarts_total",
             "pod", "domain-event-router",
             "namespace", var.consumer_namespaces.domain_event_router,
             { label = "domain-event-router" }],
            [var.cloudwatch_metric_namespace, "kube_pod_container_status_restarts_total",
             "pod", "audit-events-consumer",
             "namespace", var.consumer_namespaces.audit_events,
             { label = "audit-events-consumer" }],
            [var.cloudwatch_metric_namespace, "kube_pod_container_status_restarts_total",
             "pod", "decision-audit-consumer",
             "namespace", var.consumer_namespaces.decision_audit_events,
             { label = "decision-audit-consumer" }]
          ]
          annotations = {
            horizontal = [
              { label = "CrashLoop threshold", value = var.pod_restart_threshold, color = "#ff0000" }
            ]
          }
          yAxis = { left = { min = 0 } }
        }
      },

      # -----------------------------------------------------------------------
      # Row 3 (right): PostgreSQL Connection Errors
      # Source: CloudWatch log metric filter on the shared application log group
      # (not OTLP — these consumers have no OTel SDK).
      # -----------------------------------------------------------------------
      {
        type   = "metric"
        x      = 12
        y      = 12
        width  = 12
        height = 6
        properties = {
          title  = "PostgreSQL Connection Errors (log-derived)"
          view   = "timeSeries"
          region = var.aws_region
          period = 120
          stat   = "Sum"
          metrics = [
            [var.cloudwatch_metric_namespace, "PgConnectionErrors",
             "consumer_app", "audit-events-consumer",
             { label = "audit-events-consumer" }],
            [var.cloudwatch_metric_namespace, "PgConnectionErrors",
             "consumer_app", "decision-audit-consumer",
             { label = "decision-audit-consumer" }]
          ]
          annotations = {
            horizontal = [
              { label = "Alert threshold", value = var.pg_error_threshold, color = "#ff0000" }
            ]
          }
          yAxis = { left = { min = 0 } }
        }
      },

      # -----------------------------------------------------------------------
      # Row 4: Alarm Status widget
      # -----------------------------------------------------------------------
      {
        type   = "alarm"
        x      = 0
        y      = 18
        width  = 24
        height = 4
        properties = {
          title = "Audit Consumer — Active Alarms"
          alarms = concat(
            [for k, v in aws_cloudwatch_metric_alarm.consumer_lag_high : v.arn],
            [for k, v in aws_cloudwatch_metric_alarm.consumer_pod_restarts : v.arn],
            [for k, v in aws_cloudwatch_metric_alarm.kafka_no_consumption : v.arn],
            [for k, v in aws_cloudwatch_metric_alarm.pg_connection_errors : v.arn]
          )
        }
      }
    ]
  })
}
