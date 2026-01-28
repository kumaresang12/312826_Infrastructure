# =============================================================================
# Temporal Performanece Environment Configuration
# =============================================================================
# High availability configuration with proper resource allocation.
# Prioritizes reliability and performance.
# =============================================================================

# Environment Type
environment_type = "performance"

# Temporal Server Replicas - HA for production
temporal_server_replicas = 3

# Elasticsearch Configuration - HA for production
elasticsearch_enabled  = true
elasticsearch_replicas = 3

# Monitoring - Enabled for production
prometheus_enabled = true
grafana_enabled    = true

# Resource Limits - Production sizing
temporal_server_cpu_request    = "2"
temporal_server_cpu_limit      = "4"
temporal_server_memory_request = "4Gi"
temporal_server_memory_limit   = "8Gi"

temporal_web_cpu_request    = "1"
temporal_web_cpu_limit      = "2"
temporal_web_memory_request = "2Gi"
temporal_web_memory_limit   = "4Gi"

elasticsearch_cpu_request    = "2"
elasticsearch_cpu_limit      = "4"
elasticsearch_memory_request = "4Gi"
elasticsearch_memory_limit   = "8Gi"

# Health Check - Stricter for production
temporal_health_check_interval = 15
temporal_health_check_timeout  = 5

# Database retention
temporal_default_retention = "7d"

# PostgreSQL SSL - Enabled for production
postgresql_ssl_enabled = true
