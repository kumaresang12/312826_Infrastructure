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
litellm_pdb_enabled     = true
litellm_pdb_min_available = 2

# Ingress - Enabled with ALB
litellm_ingress_enabled = true
litellm_ingress_class   = "alb"
litellm_ingress_annotations = {
  "alb.ingress.kubernetes.io/scheme"      = "internal"
  "alb.ingress.kubernetes.io/target-type" = "ip"
}
