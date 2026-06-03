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

# Resource Limits - Overprovisioned (r6i.2xlarge = 8 vCPU / 64 GiB)
temporal_history_cpu_request    = "250m"
temporal_history_cpu_limit      = "500m"
temporal_history_memory_request = "512Mi"
temporal_history_memory_limit   = "1Gi"

temporal_frontend_cpu_request    = "250m"
temporal_frontend_cpu_limit      = "500m"
temporal_frontend_memory_request = "512Mi"
temporal_frontend_memory_limit   = "1Gi"

temporal_matching_cpu_request    = "250m"
temporal_matching_cpu_limit      = "500m"
temporal_matching_memory_request = "512Mi"
temporal_matching_memory_limit   = "4Gi"

temporal_worker_cpu_request    = "250m"
temporal_worker_cpu_limit      = "500m"
temporal_worker_memory_request = "512Mi"
temporal_worker_memory_limit   = "4Gi"

temporal_web_cpu_request    = "250m"
temporal_web_cpu_limit      = "500m"
temporal_web_memory_request = "512Mi"
temporal_web_memory_limit   = "1Gi"

temporal_admintools_cpu_request    = "250m"
temporal_admintools_cpu_limit      = "500m"
temporal_admintools_memory_request = "512Mi"
temporal_admintools_memory_limit   = "1Gi"

# Health Check - Relaxed for performance
temporal_health_check_interval = 30
temporal_health_check_timeout  = 10

# Database retention
temporal_default_retention = "3d"
