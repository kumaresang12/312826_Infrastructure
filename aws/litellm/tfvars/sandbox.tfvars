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

# Resource Configuration
litellm_resources = {
  requests = {
    memory = "1Gi"
    cpu    = "500m"
  }
  limits = {
    memory = "2Gi"
    cpu    = "1000m"
  }
}

# Database - Optional (can be enabled for testing)
litellm_use_database = false
# litellm_database_url = "postgresql://user:password@aurora-host:5432/litellm"

# Redis - Optional (can be enabled for testing)
litellm_use_redis = false
# litellm_redis_url = "redis://:password@redis-host:6379"

# HPA - Disabled for sandbox
litellm_hpa_enabled = false

# PDB - Disabled for sandbox
litellm_pdb_enabled = false

# =============================================================================
# Model Secrets from AWS Secrets Manager
# =============================================================================
litellm_model_secrets = {
  AZURE_OPENAI_API_KEY = { secret_name = "riai/sandbox/azure-openai", secret_key = "api_key" }
  AZURE_OPENAI_ENDPOINT = { secret_name = "riai/sandbox/azure-openai", secret_key = "endpoint" }
}

# =============================================================================
# Model Configuration - Minimal set for sandbox
# =============================================================================
litellm_model_list = [
  {
    model_name = "gpt-4o-mini"
    litellm_params = {
      model       = "azure/gpt-4o-mini"
      api_key     = "os.environ/AZURE_OPENAI_API_KEY"
      api_base    = "os.environ/AZURE_OPENAI_ENDPOINT"
      api_version = "2024-10-21"
    }
  },
  {
    model_name = "bedrock-claude-haiku"
    litellm_params = {
      model           = "bedrock/us.anthropic.claude-3-5-haiku-20241022-v1:0"
      aws_region_name = "us-east-1"
    }
  }
]

# Ingress - Enabled with ALB
litellm_ingress_enabled = true
litellm_ingress_class   = "alb"
litellm_ingress_annotations = {
  "alb.ingress.kubernetes.io/scheme"      = "internal"
  "alb.ingress.kubernetes.io/target-type" = "ip"
}
