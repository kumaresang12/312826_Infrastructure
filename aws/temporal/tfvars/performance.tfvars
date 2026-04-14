# =============================================================================
# Temporal Performance Environment Configuration
# =============================================================================
# Configuration for performance environments.
# Pre-production configuration nearby production settings.
# =============================================================================

# Environment Type
environment_type = "performance"

# Temporal Server Replicas - Minimal for performance
temporal_server_replicas = 1

# Elasticsearch Configuration - Minimal for performance
elasticsearch_enabled  = true
elasticsearch_replicas = 1

# Monitoring - Disabled for performance
prometheus_enabled = false
grafana_enabled    = false

# Resource Limits - Overprovisioned (r6i.2xlarge = 8 vCPU / 64 GiB)
elasticsearch_cpu_request    = "500m"
elasticsearch_cpu_limit      = "1"
elasticsearch_memory_request = "4Gi"
elasticsearch_memory_limit   = "16Gi"

temporal_history_cpu_request    = "500m"
temporal_history_cpu_limit      = "1"
temporal_history_memory_request = "2Gi"
temporal_history_memory_limit   = "8Gi"

temporal_frontend_cpu_request    = "250m"
temporal_frontend_cpu_limit      = "500m"
temporal_frontend_memory_request = "1Gi"
temporal_frontend_memory_limit   = "4Gi"

temporal_matching_cpu_request    = "250m"
temporal_matching_cpu_limit      = "500m"
temporal_matching_memory_request = "1Gi"
temporal_matching_memory_limit   = "4Gi"

temporal_worker_cpu_request    = "250m"
temporal_worker_cpu_limit      = "500m"
temporal_worker_memory_request = "1Gi"
temporal_worker_memory_limit   = "4Gi"

temporal_web_cpu_request    = "100m"
temporal_web_cpu_limit      = "500m"
temporal_web_memory_request = "256Mi"
temporal_web_memory_limit   = "1Gi"

temporal_admintools_cpu_request    = "100m"
temporal_admintools_cpu_limit      = "500m"
temporal_admintools_memory_request = "256Mi"
temporal_admintools_memory_limit   = "1Gi"

# Health Check - Relaxed for performance
temporal_health_check_interval = 30
temporal_health_check_timeout  = 10

# Database retention
temporal_default_retention = "3d"
