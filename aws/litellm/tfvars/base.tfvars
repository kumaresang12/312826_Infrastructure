# =============================================================================
# LiteLLM Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
# =============================================================================

# LiteLLM Configuration
litellm_namespace     = "litellm"
litellm_release_name  = "litellm"
litellm_chart_version = "1.92.0"   # Empty to use latest
litellm_image_tag     = "v1.92.0"

# Service Configuration
litellm_service_type = "ClusterIP"
litellm_service_port = 4000

# Security
store_credentials_in_ssm = true

# Database Name - Used when creating the database in Aurora
litellm_database_name = "litellm"

# Database Init Job Configuration
# TTL of 365 days prevents Terraform from recreating a completed job on every apply
# (TTL=0 would cause Kubernetes to delete it immediately, making it look "missing")
litellm_db_init_image           = "postgres:15-alpine"
litellm_db_init_job_ttl_seconds = 31536000

# Redis - Disabled by default (enable per environment if needed)
litellm_use_redis = false

# Ingress - Disabled by default (enable per environment if needed)
litellm_ingress_enabled = false

# HPA - Disabled by default (enable for production)
litellm_hpa_enabled = false

# PDB - Disabled by default (enable for production)
litellm_pdb_enabled = false

# Secrets store integration
enable_secrets_csi = false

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

# =============================================================================
# MCP Servers (defaults - override per environment)
# =============================================================================
# MCP secrets and servers are configured per environment to use
# environment-specific secret paths. See environment tfvars for examples.
litellm_mcp_secrets = {}
litellm_mcp_servers = {}