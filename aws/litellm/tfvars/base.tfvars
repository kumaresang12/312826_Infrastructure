# =============================================================================
# LiteLLM Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
# =============================================================================

# LiteLLM Configuration
litellm_namespace     = "litellm"
litellm_release_name  = "litellm"
litellm_chart_version = ""  # Use latest
litellm_image_tag     = "main-stable"  # Changed from main-latest due to supply chain risks (1.82.8 compromise)

# Service Configuration
litellm_service_type = "ClusterIP"
litellm_service_port = 4000

# Security
store_credentials_in_ssm = true

# Database - Disabled by default (enable per environment if needed)
litellm_use_database = false

# Redis - Disabled by default (enable per environment if needed)
litellm_use_redis = false

# Ingress - Disabled by default (enable per environment if needed)
litellm_ingress_enabled = false

# HPA - Disabled by default (enable for production)
litellm_hpa_enabled = false

# PDB - Disabled by default (enable for production)
litellm_pdb_enabled = false

# ALB Integration
enable_alb_integration     = true
use_nginx_ingress          = false   # Required for sub-path deployments (/litellm/*)
litellm_alb_path_pattern   = "/litellm"
litellm_root_path          = "/litellm"  # Sets FastAPI ROOT_PATH for correct URL generation

litellm_extra_env = {
  LITELLM_LOG       = "INFO"
  STORE_MODEL_IN_DB = "True"
}

# =============================================================================
# IRSA & Model Secrets (defaults - override per environment)
# =============================================================================
enable_irsa    = true
enable_bedrock = true