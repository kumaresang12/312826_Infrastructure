# =============================================================================
# Temporal Test Environment Configuration
# =============================================================================
# Configuration for test/QA environments.
# Similar to sandbox with settings optimized for testing workflows.
# =============================================================================

# Environment Type
environment_type = "test"

# Temporal Server Replicas - Minimal for test
temporal_server_replicas = 1

# Elasticsearch Configuration - Minimal for test
elasticsearch_enabled  = true
elasticsearch_replicas = 1

# Monitoring - Disabled for test
prometheus_enabled = false
grafana_enabled    = false

# Resource Limits - Minimal for test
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

# Health Check - Relaxed for test
temporal_health_check_interval = 30
temporal_health_check_timeout  = 10

# Database retention
temporal_default_retention = "3d"
