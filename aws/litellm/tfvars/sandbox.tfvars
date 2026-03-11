# =============================================================================
# LiteLLM Sandbox Environment Configuration
# =============================================================================
# Minimal resources for development and testing.
# Prioritizes cost savings over high availability.
# =============================================================================

# Environment Type
environment_type = "sandbox"

# Wait for deployment - disabled for sandbox troubleshooting
litellm_wait_for_deployment = false

# Replicas - Single instance for sandbox
litellm_replicas = 1

# Resource Configuration - Minimal for sandbox
litellm_resources = {
  requests = {
    memory = "512Mi"
    cpu    = "250m"
  }
  limits = {
    memory = "1Gi"
    cpu    = "1000m"
  }
}

# Database - Optional (can be enabled for testing)
litellm_use_database = false
# litellm_database_url = "postgresql://user:password@aurora-host:5432/litellm"

# Redis - Optional (can be enabled for testing)
litellm_use_redis = false
# litellm_redis_url = "redis://:password@redis-host:6379"

# UI Authentication - Auto-generated password
litellm_ui_username = "admin"
# litellm_ui_password will be auto-generated

# HPA - Disabled for sandbox
litellm_hpa_enabled = false

# PDB - Disabled for sandbox
litellm_pdb_enabled = false

# Ingress - Can be enabled for testing
litellm_ingress_enabled = false
