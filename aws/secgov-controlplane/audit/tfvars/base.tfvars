# =============================================================================
# Audit Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
# =============================================================================

# Audit Configuration
audit_namespace     = "audit"
audit_database_name = "audit"
audit_db_user       = "audit_user"

# Use SSM for Aurora endpoint (set to false to use explicit aurora_endpoint)
use_aurora_ssm = true

# PostgreSQL Configuration
postgresql_port     = 5432
postgresql_ssl_mode = "require"

# Database Init Job Configuration
db_init_image           = "postgres:15-alpine"
db_init_job_ttl_seconds = 300
