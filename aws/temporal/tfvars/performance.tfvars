# =============================================================================
# Temporal Performance Environment Configuration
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

# Resource Limits - Right-sized per devops-rightsizing-recommendations.md
elasticsearch_cpu_request    = "10m"
elasticsearch_cpu_limit      = "250m"
elasticsearch_memory_request = "2304Mi"
elasticsearch_memory_limit   = "2368Mi"

temporal_history_cpu_request    = "100m"
temporal_history_cpu_limit      = "100m"
temporal_history_memory_request = "512Mi"
temporal_history_memory_limit   = "512Mi"

temporal_frontend_cpu_request    = "10m"
temporal_frontend_cpu_limit      = "50m"
temporal_frontend_memory_request = "128Mi"
temporal_frontend_memory_limit   = "128Mi"

temporal_matching_cpu_request    = "25m"
temporal_matching_cpu_limit      = "50m"
temporal_matching_memory_request = "128Mi"
temporal_matching_memory_limit   = "192Mi"

temporal_worker_cpu_request    = "10m"
temporal_worker_cpu_limit      = "25m"
temporal_worker_memory_request = "128Mi"
temporal_worker_memory_limit   = "128Mi"

temporal_web_cpu_request    = "10m"
temporal_web_cpu_limit      = "10m"
temporal_web_memory_request = "64Mi"
temporal_web_memory_limit   = "64Mi"

temporal_admintools_cpu_request    = "10m"
temporal_admintools_cpu_limit      = "10m"
temporal_admintools_memory_request = "64Mi"
temporal_admintools_memory_limit   = "64Mi"

# Health Check - Stricter for production
temporal_health_check_interval = 15
temporal_health_check_timeout  = 5

# Database retention
temporal_default_retention = "7d"

# PostgreSQL SSL - Enabled for production
postgresql_ssl_enabled = true
