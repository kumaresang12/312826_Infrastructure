# =============================================================================
# Base Configuration - Shared across all environments
# =============================================================================

# Release Information
kafka_namespace     = "kafka"
kafka_release_name  = "kafka"
kafka_chart_version = "13.2.0"
kafka_image_tag     = "7.2.1"  # Confluent Platform version

# Service Configuration
kafka_service_port = 9092
kafka_service_type = "ClusterIP"

# Metrics - Enable Prometheus metrics
kafka_metrics_enabled = true

# Storage Class
kafka_storage_class = "gp3-encrypted"

# Store connection info in SSM
store_credentials_in_ssm = true
