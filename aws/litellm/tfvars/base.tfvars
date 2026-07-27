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
litellm_image_tag     = "main-latest"

# Service Configuration
litellm_service_type = "ClusterIP"
litellm_service_port = 4000

# Security
store_credentials_in_ssm = true

# Database - Embedded by default (overridden to external for all environment types, kept for compatibility)
litellm_database_mode = "embedded"

# Database Name - Used when creating database in Aurora (external mode only)
litellm_database_name = "litellm"

# Database Init Job Configuration
litellm_db_init_image           = "postgres:15-alpine"
# TTL > Deploy-Frequenz verhindert, dass Terraform den Job bei jedem Apply neu erstellt!
# Bei TTL=0 löscht Kubernetes den Job sofort → Terraform sieht "missing" → erstellt neu
# 31536000 Sekunden = 365 Tage - verhindert Recreate, Completed Jobs verbrauchen keine Runtime-Ressourcen
litellm_db_init_job_ttl_seconds = 31536000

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

# =============================================================================
# Dynatrace OpenTelemetry (auto-enabled by workflow when DYNATRACE_API_URL is set)
# =============================================================================
enable_dynatrace_otel = false

# =============================================================================
# MCP Servers (defaults - override per environment)
# =============================================================================
# MCP secrets and servers are configured per environment to use
# environment-specific secret paths. See environment tfvars for examples.
litellm_mcp_secrets = {}
litellm_mcp_servers = {}