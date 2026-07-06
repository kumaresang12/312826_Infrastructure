# =============================================================================
# TimescaleDB Sandbox Environment Configuration
# =============================================================================
# Minimal resources for development and testing.
# Prioritizes cost savings over high availability.
# =============================================================================

# Environment Type
environment_type = "sandbox"

# TimescaleDB Replicas - Single replica for sandbox
timescaledb_replicas = 1

# Resource Configuration - Minimal for sandbox
timescaledb_cpu_request    = "250m"
timescaledb_cpu_limit      = "1"
timescaledb_memory_request = "512Mi"
timescaledb_memory_limit   = "1Gi"
timescaledb_storage_size   = "5Gi"

# PostgreSQL Tuning - Conservative for sandbox
timescaledb_max_connections        = 50
timescaledb_shared_buffers         = "128MB"
timescaledb_work_mem               = "8MB"
timescaledb_maintenance_work_mem   = "256MB"
timescaledb_effective_cache_size   = "512MB"
