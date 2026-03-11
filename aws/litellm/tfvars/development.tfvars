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

# Resource Configuration - Custom image with MCP tools needs more memory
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

# Database - Enabled for development
litellm_use_database = true
# litellm_database_url = "postgresql://user:password@aurora-host:5432/litellm"

# Redis - Enabled for development
litellm_use_redis = true
# litellm_redis_url = "redis://:password@redis-host:6379"

# HPA - Basic autoscaling
litellm_hpa_enabled       = true
litellm_hpa_min_replicas  = 2
litellm_hpa_max_replicas  = 5
litellm_hpa_target_cpu    = 70
litellm_hpa_target_memory = 80

# PDB - Disabled for development (not critical)
litellm_pdb_enabled = false

# Ingress - Enabled with ALB
litellm_ingress_enabled = true
litellm_ingress_class   = "alb"
litellm_ingress_annotations = {
  "alb.ingress.kubernetes.io/scheme"      = "internal"
  "alb.ingress.kubernetes.io/target-type" = "ip"
}
