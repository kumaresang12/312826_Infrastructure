# =============================================================================
# Temporal Development Environment Configuration
# =============================================================================
# Configuration for development environments.
# Similar to sandbox with minimal resources for development workflows.
# =============================================================================

# Environment Type
environment_type = "development"

# Temporal Server Replicas - Minimal for development
temporal_server_replicas = 1

# Elasticsearch Configuration - Minimal for development
elasticsearch_enabled  = true
elasticsearch_replicas = 1

# Monitoring - Disabled for development
prometheus_enabled = false
grafana_enabled    = false

# Resource Limits - Right-sized per devops-rightsizing-recommendations.md
elasticsearch_cpu_request    = "100m"
elasticsearch_cpu_limit      = "250m"
elasticsearch_memory_request = "2304Mi"
elasticsearch_memory_limit   = "2368Mi"

temporal_history_cpu_request    = "100m"
temporal_history_cpu_limit      = "100m"
temporal_history_memory_request = "512Mi"
temporal_history_memory_limit   = "512Mi"

temporal_frontend_cpu_request    = "100m"
temporal_frontend_cpu_limit      = "100m"
temporal_frontend_memory_request = "128Mi"
temporal_frontend_memory_limit   = "128Mi"

temporal_matching_cpu_request    = "100m"
temporal_matching_cpu_limit      = "100m"
temporal_matching_memory_request = "128Mi"
temporal_matching_memory_limit   = "192Mi"

temporal_worker_cpu_request    = "100m"
temporal_worker_cpu_limit      = "100m"
temporal_worker_memory_request = "128Mi"
temporal_worker_memory_limit   = "128Mi"

temporal_web_cpu_request    = "100m"
temporal_web_cpu_limit      = "100m"
temporal_web_memory_request = "64Mi"
temporal_web_memory_limit   = "64Mi"

temporal_admintools_cpu_request    = "100m"
temporal_admintools_cpu_limit      = "100m"
temporal_admintools_memory_request = "64Mi"
temporal_admintools_memory_limit   = "64Mi"

# Health Check - Relaxed for development
temporal_health_check_interval = 30
temporal_health_check_timeout  = 10

# Database retention
temporal_default_retention = "3d"
