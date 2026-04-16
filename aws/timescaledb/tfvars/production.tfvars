# =============================================================================
# TimescaleDB Production Environment Configuration
# =============================================================================
# High availability configuration with proper resource allocation.
# Prioritizes reliability and performance.
# =============================================================================

# Environment Type
environment_type = "production"

# TimescaleDB Replicas - Single replica production deployment
timescaledb_replicas = 1

# Resource Configuration - Production sizing
timescaledb_cpu_request    = "2"
timescaledb_cpu_limit      = "4"
timescaledb_memory_request = "4Gi"
timescaledb_memory_limit   = "8Gi"
timescaledb_storage_size   = "100Gi"

# PostgreSQL Tuning - Production tuning
timescaledb_max_connections        = 200
timescaledb_shared_buffers         = "2GB"
timescaledb_work_mem               = "64MB"
timescaledb_maintenance_work_mem   = "1GB"
timescaledb_effective_cache_size   = "6GB"
