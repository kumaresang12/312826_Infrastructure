# =============================================================================
# Keycloak Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
# =============================================================================

# Keycloak Configuration
keycloak_namespace   = "keycloak"
keycloak_service_port = 8080

# Use SSM for Aurora endpoint (set to false to use explicit aurora_endpoint)
use_aurora_ssm = true

# Keycloak Admin Configuration
keycloak_admin_user = "admin"

# External OIDC Identity Provider Configuration
oidc_identity_provider_alias        = "accenture-oidc"
oidc_identity_provider_display_name = "Accenture ESO"

# SMTP Configuration (defaults)
smtp_host = "smtp.example.com"
smtp_port = "587"
smtp_user = ""

# ALB Configuration
keycloak_health_check_path = "/keycloak/realms/master"
alb_listener_rule_priority = 100

# Resource Limits (base defaults)
keycloak_cpu_request    = "500m"
keycloak_cpu_limit      = "2"
keycloak_memory_request = "1Gi"
keycloak_memory_limit   = "2Gi"

# =============================================================================
# IAM Groups Configuration (RIAI-8278)
# =============================================================================
oidc_access_claim_value = "riai-access"
