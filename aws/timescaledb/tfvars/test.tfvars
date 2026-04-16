# =============================================================================
# TimescaleDB Test Environment Configuration
# =============================================================================
# Configuration for test/QA environments.
# Similar to sandbox with settings optimized for testing workflows.
# =============================================================================

# Environment Type
environment_type = "test"

# TimescaleDB Replicas - Single replica for test
timescaledb_replicas = 1

# Resource Configuration - Minimal for test
timescaledb_cpu_request    = "250m"
timescaledb_cpu_limit      = "1"
timescaledb_memory_request = "512Mi"
timescaledb_memory_limit   = "1Gi"
timescaledb_storage_size   = "10Gi"

# PostgreSQL Tuning - Conservative for test
timescaledb_max_connections        = 50
timescaledb_shared_buffers         = "128MB"
timescaledb_work_mem               = "8MB"
timescaledb_maintenance_work_mem   = "256MB"
timescaledb_effective_cache_size   = "512MB"
