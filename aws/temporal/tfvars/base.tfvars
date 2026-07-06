# =============================================================================
# Temporal Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
# =============================================================================

# Temporal Configuration
temporal_namespace    = "temporal"
temporal_release_name = "temporal"

# Use SSM for Aurora endpoint (set to false to use explicit postgresql_host)
use_aurora_ssm = true

# Use SSM for Keycloak realm URL (set to false to use explicit keycloak_realm_url)
use_keycloak_ssm = false

# PostgreSQL Configuration
postgresql_port = "5432"
postgresql_user = "admincoe"

# PostgreSQL SSL Configuration
# Aurora PostgreSQL requires SSL by default (rds.force_ssl=1)
# Using 'require' mode instead of 'verify-full' because the Temporal Helm chart
# schema job doesn't support mounting CA certificates for verification
postgresql_ssl_enabled = true
postgresql_ssl_mode    = "require"
rds_ca_cert_url        = "https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem"

# Temporal Service Configuration
temporal_frontend_port = 7233
temporal_web_port      = 8080

# ALB Configuration
temporal_health_check_path = "/temporal"
alb_listener_rule_priority = 110

# Health Check Configuration
temporal_health_check_interval = 30
temporal_health_check_timeout  = 5
