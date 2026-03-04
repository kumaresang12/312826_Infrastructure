# =============================================================================
# Base Configuration - Shared across all environments
# =============================================================================

# Release Information
kafka_namespace     = "kafka"
kafka_release_name  = "kafka"
kafka_chart_version = "30.1.6"

# Service Configuration
kafka_service_port = 9092

# Security - SASL disabled by default (enable per environment if needed)
# kafka_enable_sasl = false
# kafka_sasl_mechanism = "SCRAM-SHA-256"

# Metrics - Enable Prometheus metrics
kafka_metrics_enabled = true

# Storage Class
kafka_storage_class_name = "gp3-encrypted"

# Store connection info in SSM
store_credentials_in_ssm = true
