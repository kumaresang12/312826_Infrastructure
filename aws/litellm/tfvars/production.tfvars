# =============================================================================
# LiteLLM Production Environment Configuration
# =============================================================================
# Production-grade configuration with high availability and monitoring.
# Prioritizes reliability and performance.
# =============================================================================

# Environment Type
environment_type = "production"

# Replicas - Multiple for HA
litellm_replicas = 3

# Resource Configuration - Production-grade
litellm_resources = {
  requests = {
    memory = "512Mi"
    cpu    = "500m"
  }
  limits = {
    memory = "2Gi"
    cpu    = "2000m"
  }
}

# Database - Enabled for production (persistence required)
litellm_use_database = true
# litellm_database_url = "postgresql://user:password@aurora-host:5432/litellm"

# Redis - Enabled for production (caching and rate limiting)
litellm_use_redis = true
# litellm_redis_url = "redis://:password@redis-host:6379"

# HPA - Production autoscaling
litellm_hpa_enabled       = true
litellm_hpa_min_replicas  = 3
litellm_hpa_max_replicas  = 10
litellm_hpa_target_cpu    = 75
litellm_hpa_target_memory = 80

# PDB - Enabled for HA (critical for production)
litellm_pdb_enabled       = true
litellm_pdb_min_available = 2

# =============================================================================
# Model Secrets from AWS Secrets Manager
# =============================================================================
litellm_model_secrets = {
  AZURE_OPENAI_API_KEY  = { secret_name = "riai/prod/azure-openai", secret_key = "api_key" }
  AZURE_OPENAI_ENDPOINT = { secret_name = "riai/prod/azure-openai", secret_key = "endpoint" }
  ANTHROPIC_API_KEY     = { secret_name = "riai/prod/anthropic-api-key" }
}

# =============================================================================
# Model Configuration - Full production model set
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
litellm_ingress_enabled     = true
litellm_ingress_class       = "alb"
litellm_ingress_tls_enabled = true
litellm_ingress_annotations = {
  "alb.ingress.kubernetes.io/scheme"          = "internal"
  "alb.ingress.kubernetes.io/target-type"     = "ip"
  "alb.ingress.kubernetes.io/ssl-policy"      = "ELBSecurityPolicy-TLS-1-2-2017-01"
  "alb.ingress.kubernetes.io/listen-ports"    = "[{\"HTTPS\": 443}]"
  "alb.ingress.kubernetes.io/healthcheck-path" = "/health"
}
