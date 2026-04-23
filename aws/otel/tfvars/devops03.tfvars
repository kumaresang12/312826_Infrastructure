# =============================================================================
# DevOps03 OTEL Environment Configuration
# =============================================================================

aws_region       = "us-east-1"
environment_name = "devops03"
client_id        = "devops03"
environment_type = "sandbox"

# ADOT Collector
adot_namespace        = "adot"
adot_chart_version    = "0.108.0"
adot_image_tag        = "v0.43.1"
adot_deployment_mode  = "deployment"

adot_resources = {
  requests_cpu    = "100m"
  requests_memory = "128Mi"
  limits_cpu      = "500m"
  limits_memory   = "256Mi"
}

# Consumers
consumer_namespace        = "security-api"
consumer_log_group_prefix = "/riai/audit-consumers"
log_retention_days        = 7

# CloudWatch
cloudwatch_metric_namespace = "RIAI/AuditConsumers"

# Alarm thresholds — devops03 is a shared dev environment
consumer_lag_threshold             = 500
lag_alarm_evaluation_periods       = 3
pod_restart_threshold              = 5
no_consumption_evaluation_periods  = 3
pg_error_threshold                 = 10

# Kafka
kafka_namespace     = "kafka"
kafka_exporter_port = 9404
