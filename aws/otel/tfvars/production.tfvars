# =============================================================================
# Production OTEL Environment Configuration
# Stricter thresholds — alerts faster, longer log retention.
# =============================================================================

environment_type = "production"

# ADOT Collector — daemonset for node-level metrics in production
adot_namespace        = "adot"
adot_chart_version    = "0.108.0"
adot_image_tag        = "v0.43.1"
adot_deployment_mode  = "deployment"

adot_resources = {
  requests_cpu    = "500m"
  requests_memory = "512Mi"
  limits_cpu      = "2000m"
  limits_memory   = "1Gi"
}

# Consumers
consumer_namespace        = "security-api"
consumer_log_group_prefix = "/riai/audit-consumers"
log_retention_days        = 90

# CloudWatch
cloudwatch_metric_namespace = "RIAI/AuditConsumers"

# Alarm thresholds — tighter in production
consumer_lag_threshold             = 1000
lag_alarm_evaluation_periods       = 5
pod_restart_threshold              = 3
no_consumption_evaluation_periods  = 2  # alert after 10 min instead of 15
pg_error_threshold                 = 3

# Kafka
kafka_namespace     = "kafka"
kafka_exporter_port = 9308
