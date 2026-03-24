# =============================================================================
# Audit Production Environment Configuration
# =============================================================================
# Production-grade configuration with stricter settings.
# =============================================================================

# Environment Type
environment_type = "production"

# Job Configuration - Clean up quickly in production
db_init_job_ttl_seconds = 120

# SSL Mode - Use verify-full in production for enhanced security
postgresql_ssl_mode = "verify-full"
