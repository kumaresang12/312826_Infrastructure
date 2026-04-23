# =============================================================================
# Development OTEL Environment Configuration
# =============================================================================

environment_type = "development"

# ADOT Collector
adot_namespace        = "adot"
adot_chart_version    = "0.108.0"
adot_image_tag        = "v0.43.1"
adot_deployment_mode  = "deployment"

adot_resources = {
  requests_cpu    = "200m"
  requests_memory = "256Mi"
  limits_cpu      = "1000m"
  limits_memory   = "512Mi"
}

# Consumers
consumer_namespace        = "security-api"
consumer_log_group_prefix = "/riai/audit-consumers"
log_retention_days        = 14

# CloudWatch
cloudwatch_metric_namespace = "RIAI/AuditConsumers"

# Alarm thresholds — standard development values
consumer_lag_threshold             = 1000
lag_alarm_evaluation_periods       = 5
pod_restart_threshold              = 3
no_consumption_evaluation_periods  = 3
pg_error_threshold                 = 5

# Kafka
kafka_namespace     = "kafka"
kafka_exporter_port = 9404
