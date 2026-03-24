# =============================================================================
# LiteLLM Performance Environment Configuration
# =============================================================================
# Higher resources for performance testing and load testing.
# =============================================================================

# Environment Type
environment_type = "performance"

# Replicas - Multiple for load testing
litellm_replicas = 3

# Resource Configuration - Higher limits for performance testing
litellm_resources = {
  requests = {
    memory = "1Gi"
    cpu    = "500m"
  }
  limits = {
    memory = "2Gi"
    cpu    = "2000m"
  }
}

# Database - Enabled
litellm_use_database = true
# litellm_database_url = "postgresql://user:password@aurora-host:5432/litellm"

# Redis - Enabled
litellm_use_redis = true
# litellm_redis_url = "redis://:password@redis-host:6379"

# HPA - Aggressive scaling for performance testing
litellm_hpa_enabled       = true
litellm_hpa_min_replicas  = 3
litellm_hpa_max_replicas  = 15
litellm_hpa_target_cpu    = 70
litellm_hpa_target_memory = 75

# PDB - Enabled for HA
litellm_pdb_enabled       = true
litellm_pdb_min_available = 2

# =============================================================================
# Model Secrets from AWS Secrets Manager
# =============================================================================
litellm_model_secrets = {
  AZURE_OPENAI_API_KEY  = { secret_name = "riai/perf/azure-openai", secret_key = "api_key" }
  AZURE_OPENAI_ENDPOINT = { secret_name = "riai/perf/azure-openai", secret_key = "endpoint" }
  ANTHROPIC_API_KEY     = { secret_name = "riai/perf/anthropic-api-key" }
}

# =============================================================================
# Model Configuration - Same as production for load benchmarking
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
    model_name = "claude-3-5-sonnet"
    litellm_params = {
      model   = "anthropic/claude-3-5-sonnet-20241022"
      api_key = "os.environ/ANTHROPIC_API_KEY"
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
    model_name = "bedrock-claude-sonnet"
    litellm_params = {
      model           = "bedrock/us.anthropic.claude-3-5-sonnet-20241022-v2:0"
      aws_region_name = "us-east-1"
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
