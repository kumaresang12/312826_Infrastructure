# =============================================================================
# TimescaleDB Performance Environment Configuration
# =============================================================================
# Configuration for performance environments.
# Pre-production configuration nearby production settings.
# =============================================================================

# Environment Type
environment_type = "performance"

# TimescaleDB Replicas - Single replica for performance testing
timescaledb_replicas = 1

# Resource Configuration - Overprovisioned for performance testing
timescaledb_cpu_request    = "250m"
timescaledb_cpu_limit      = "1"
timescaledb_memory_request = "512Mi"
timescaledb_memory_limit   = "1Gi"
timescaledb_storage_size   = "10Gi"

# PostgreSQL Tuning - Tuned for performance testing
timescaledb_max_connections        = 200
timescaledb_shared_buffers         = "2GB"
timescaledb_work_mem               = "64MB"
timescaledb_maintenance_work_mem   = "1GB"
timescaledb_max_connections        = 50
timescaledb_shared_buffers         = "128MB"
timescaledb_work_mem               = "8MB"
timescaledb_maintenance_work_mem   = "256MB"
timescaledb_effective_cache_size   = "512MB"
