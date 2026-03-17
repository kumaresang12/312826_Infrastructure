# =============================================================================
# LiteLLM Production Environment Configuration - special for demo01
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
litellm_pdb_enabled     = true
litellm_pdb_min_available = 2

# Ingress - Enabled with ALB
#demo01: true -> false / the hostname is missing - ToDo: What ingess are we using here?
#litellm_ingress_enabled     = true
litellm_ingress_enabled     = false
litellm_ingress_class       = "alb"
#demo01: true -> false / the hostname is missing - ToDo: What ingess are we using here?
#litellm_ingress_tls_enabled = true
litellm_ingress_tls_enabled = false
litellm_ingress_annotations = {
  "alb.ingress.kubernetes.io/scheme"          = "internal"
  "alb.ingress.kubernetes.io/target-type"     = "ip"
  "alb.ingress.kubernetes.io/ssl-policy"      = "ELBSecurityPolicy-TLS-1-2-2017-01"
  "alb.ingress.kubernetes.io/listen-ports"    = "[{\"HTTPS\": 443}]"
  "alb.ingress.kubernetes.io/healthcheck-path" = "/health"
}

# =============================================================================
# Model Secrets - Override production paths for the staging account
# =============================================================================
# The staging account does not have Azure/Anthropic secrets.
# Using Bedrock instead (IAM-based, no API keys required).
# =============================================================================
litellm_model_secrets = {}

# =============================================================================
# Model Configuration - Bedrock models for staging/demo01
# =============================================================================
litellm_model_list = [
  {
    model_name = "bedrock-claude-sonnet-4-5"
    litellm_params = {
      model           = "bedrock/us.anthropic.claude-sonnet-4-5-20250929-v1:0"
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
