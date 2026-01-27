# =============================================================================
# Temporal Performance Environment Configuration
# =============================================================================
# Configuration for performance/load testing environments.
# Similar to production with high availability and proper resource allocation.
# =============================================================================

# Environment Type
environment_type = "performance"

# Temporal Server Replicas - Minimal for dev/sandbox
temporal_server_replicas = 1

# Elasticsearch Configuration - Minimal for sandbox
elasticsearch_enabled  = true
elasticsearch_replicas = 1

# Monitoring - Disabled for sandbox
prometheus_enabled = false
grafana_enabled    = false

# Resource Limits - Minimal for sandbox
temporal_server_cpu_request    = "500m"
temporal_server_cpu_limit      = "2"
temporal_server_memory_request = "1Gi"
temporal_server_memory_limit   = "2Gi"

temporal_web_cpu_request    = "250m"
temporal_web_cpu_limit      = "1"
temporal_web_memory_request = "512Mi"
temporal_web_memory_limit   = "1Gi"

elasticsearch_cpu_request    = "500m"
elasticsearch_cpu_limit      = "1"
elasticsearch_memory_request = "1Gi"
elasticsearch_memory_limit   = "2Gi"

# Health Check - Relaxed for sandbox
temporal_health_check_interval = 30
temporal_health_check_timeout  = 10

# Database retention
temporal_default_retention = "7d"
