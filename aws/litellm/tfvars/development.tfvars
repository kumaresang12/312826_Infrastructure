# =============================================================================
# LiteLLM Development Environment Configuration
# =============================================================================
# Standard resources for development environment.
# Balance between cost and functionality.
# =============================================================================

# Environment Type
environment_type = "development"

# Replicas - 2 for basic HA
litellm_replicas = 2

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

# Database - Disabled for development
litellm_use_database = false
# litellm_database_url = "postgresql://user:password@aurora-host:5432/litellm"

# Redis - Disabled for development
litellm_use_redis = false
# litellm_redis_url = "redis://:password@redis-host:6379"

# HPA - Basic autoscaling
litellm_hpa_enabled       = true
litellm_hpa_min_replicas  = 2
litellm_hpa_max_replicas  = 5
litellm_hpa_target_cpu    = 70
litellm_hpa_target_memory = 80

# PDB - Disabled for development (not critical)
litellm_pdb_enabled = false

# =============================================================================
# Model Secrets from AWS Secrets Manager
# =============================================================================
litellm_model_secrets = {
  AZURE_OPENAI_API_KEY  = { secret_name = "riai/dev/azure-openai", secret_key = "api_key" }
  AZURE_OPENAI_ENDPOINT = { secret_name = "riai/dev/azure-openai", secret_key = "endpoint" }
  ANTHROPIC_API_KEY     = { secret_name = "riai/dev/anthropic-api-key" }
}

# =============================================================================
# Model Configuration - Development set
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
    model_name = "gpt-4o"
    litellm_params = {
      model       = "azure/gpt-4o"
      api_key     = "os.environ/AZURE_OPENAI_API_KEY"
      api_base    = "os.environ/AZURE_OPENAI_ENDPOINT"
      api_version = "2024-10-21"
    }
  },
  {
    model_name = "claude-3-5-haiku"
    litellm_params = {
      model   = "anthropic/claude-3-5-haiku-20241022"
      api_key = "os.environ/ANTHROPIC_API_KEY"
    }
  },
  {
    model_name = "bedrock-claude-haiku"
    litellm_params = {
      model           = "bedrock/us.anthropic.claude-3-5-haiku-20241022-v1:0"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "bedrock-claude-sonnet"
    litellm_params = {
      model           = "bedrock/us.anthropic.claude-3-5-sonnet-20241022-v2:0"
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
