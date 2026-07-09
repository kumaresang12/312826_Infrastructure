# =============================================================================
# Temporal Module - production profile
# =============================================================================
environment_type = "production"

temporal_server_replicas   = 2
temporal_default_retention = "7d"

# --- History ---
temporal_history_cpu_request    = "500m"
temporal_history_cpu_limit      = "2"
temporal_history_memory_request = "1Gi"
temporal_history_memory_limit   = "2Gi"

# --- Frontend ---
temporal_frontend_cpu_request    = "250m"
temporal_frontend_cpu_limit      = "1"
temporal_frontend_memory_request = "512Mi"
temporal_frontend_memory_limit   = "1Gi"

# --- Matching ---
temporal_matching_cpu_request    = "250m"
temporal_matching_cpu_limit      = "1"
temporal_matching_memory_request = "512Mi"
temporal_matching_memory_limit   = "1Gi"

# --- Worker ---
temporal_worker_cpu_request    = "250m"
temporal_worker_cpu_limit      = "1"
temporal_worker_memory_request = "512Mi"
temporal_worker_memory_limit   = "1Gi"

# --- Web ---
temporal_web_cpu_request    = "100m"
temporal_web_cpu_limit      = "500m"
temporal_web_memory_request = "128Mi"
temporal_web_memory_limit   = "256Mi"

# --- Admin Tools ---
temporal_admintools_cpu_request    = "100m"
temporal_admintools_cpu_limit      = "500m"
temporal_admintools_memory_request = "128Mi"
temporal_admintools_memory_limit   = "256Mi"
