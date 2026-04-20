# =============================================================================
# TimescaleDB Development Environment Configuration
# =============================================================================
# Configuration for development environments.
# Similar to sandbox with minimal resources for development workflows.
# =============================================================================

# Environment Type
environment_type = "development"

# TimescaleDB Replicas - Single replica for development
timescaledb_replicas = 1

# Resource Configuration - Minimal for development
timescaledb_cpu_request    = "250m"
timescaledb_cpu_limit      = "1"
timescaledb_memory_request = "512Mi"
timescaledb_memory_limit   = "1Gi"
timescaledb_storage_size   = "10Gi"

# PostgreSQL Tuning - Conservative for development
timescaledb_max_connections        = 50
timescaledb_shared_buffers         = "128MB"
timescaledb_work_mem               = "8MB"
timescaledb_maintenance_work_mem   = "256MB"
timescaledb_effective_cache_size   = "512MB"
