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
  AZURE_OPENAI_API_KEY = { secret_name = "riai/dev/azure-openai", secret_key = "api_key" }
  AZURE_OPENAI_ENDPOINT = { secret_name = "riai/dev/azure-openai", secret_key = "endpoint" }
}

# =============================================================================
# Model Configuration - Development set
# =============================================================================
litellm_model_list = [
  {
    model_name = "gpt-4o"
    litellm_params = {
      model       = "azure/gpt-4o"
      api_key     = "os.environ/AZURE_OPENAI_API_KEY"
      api_base    = "os.environ/AZURE_OPENAI_ENDPOINT"
      api_version = "2025-01-01-preview"
    }
  },
  {
    model_name = "gpt-4o-mini"
    litellm_params = {
      model       = "azure/gpt-4o-mini"
      api_key     = "os.environ/AZURE_OPENAI_API_KEY"
      api_base    = "os.environ/AZURE_OPENAI_ENDPOINT"
      api_version = "2025-01-01-preview"
    }
  },
  {
    model_name = "gpt-5-mini"
    litellm_params = {
      model       = "azure/gpt5_series/gpt-5-mini"
      api_key     = "os.environ/AZURE_OPENAI_API_KEY"
      api_base    = "os.environ/AZURE_OPENAI_ENDPOINT"
      api_version = "2025-04-01-preview"
    }
  },
  {
    model_name = "gpt-5.1-chat"
    litellm_params = {
      model       = "azure/gpt5_series/gpt-5.1-chat"
      api_key     = "os.environ/AZURE_OPENAI_API_KEY"
      api_base    = "os.environ/AZURE_OPENAI_ENDPOINT"
      api_version = "2025-04-01-preview"
    }
  },
  {
    model_name = "bedrock-claude-haiku-4-5"
    litellm_params = {
      model           = "bedrock/us.anthropic.claude-haiku-4-5-20251001-v1:0"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "bedrock-claude-sonnet-4-5"
    litellm_params = {
      model           = "bedrock/us.anthropic.claude-sonnet-4-5-20250929-v1:0"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "bedrock-claude-sonnet-3-7"
    litellm_params = {
      model           = "bedrock/us.anthropic.claude-3-7-sonnet-20250219-v1:0"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "qwen.qwen3-next-80b-a3b"
    litellm_params = {
      model           = "bedrock/qwen.qwen3-next-80b-a3b"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "cohere.embed-multilingual-v3"
    litellm_params = {
      model           = "bedrock/cohere.embed-multilingual-v3"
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
