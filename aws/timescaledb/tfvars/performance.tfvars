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
timescaledb_cpu_request    = "1"
timescaledb_cpu_limit      = "4"
timescaledb_memory_request = "4Gi"
timescaledb_memory_limit   = "8Gi"
timescaledb_storage_size   = "50Gi"

# PostgreSQL Tuning - Tuned for performance testing
timescaledb_max_connections        = 200
timescaledb_shared_buffers         = "2GB"
timescaledb_work_mem               = "64MB"
timescaledb_maintenance_work_mem   = "1GB"
timescaledb_effective_cache_size   = "6GB"
