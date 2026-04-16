# =============================================================================
# TimescaleDB Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
# =============================================================================

# TimescaleDB Configuration
timescaledb_namespace    = "timescaledb"
timescaledb_service_port = 5432
timescaledb_image        = "timescale/timescaledb-ha:pg17"
timescaledb_database_name = "timescaledb"

# Storage Configuration
timescaledb_storage_class = "ebs-gp3-sc"

# Resource Limits (base defaults)
timescaledb_cpu_request    = "500m"
timescaledb_cpu_limit      = "2"
timescaledb_memory_request = "1Gi"
timescaledb_memory_limit   = "2Gi"
timescaledb_storage_size   = "10Gi"

# PostgreSQL Tuning (base defaults)
timescaledb_max_connections        = 100
timescaledb_shared_buffers         = "256MB"
timescaledb_work_mem               = "16MB"
timescaledb_maintenance_work_mem   = "512MB"
timescaledb_effective_cache_size   = "1GB"
