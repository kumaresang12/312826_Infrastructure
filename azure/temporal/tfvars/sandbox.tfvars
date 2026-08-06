# =============================================================================
# Temporal Module - sandbox profile
# =============================================================================
environment_type = "sandbox"

temporal_server_replicas   = 1
temporal_default_retention = "3d"

# --- History ---
temporal_history_cpu_request    = "100m"
temporal_history_cpu_limit      = "100m"
temporal_history_memory_request = "512Mi"
temporal_history_memory_limit   = "512Mi"

# --- Frontend ---
temporal_frontend_cpu_request    = "50m"
temporal_frontend_cpu_limit      = "50m"
temporal_frontend_memory_request = "128Mi"
temporal_frontend_memory_limit   = "128Mi"

# --- Matching ---
temporal_matching_cpu_request    = "50m"
temporal_matching_cpu_limit      = "50m"
temporal_matching_memory_request = "128Mi"
temporal_matching_memory_limit   = "192Mi"

# --- Worker ---
temporal_worker_cpu_request    = "50m"
temporal_worker_cpu_limit      = "50m"
temporal_worker_memory_request = "128Mi"
temporal_worker_memory_limit   = "128Mi"

# --- Web ---
temporal_web_cpu_request    = "50m"
temporal_web_cpu_limit      = "50m"
temporal_web_memory_request = "64Mi"
temporal_web_memory_limit   = "64Mi"

# --- Admin Tools ---
temporal_admintools_cpu_request    = "50m"
temporal_admintools_cpu_limit      = "50m"
temporal_admintools_memory_request = "64Mi"
temporal_admintools_memory_limit   = "64Mi"
