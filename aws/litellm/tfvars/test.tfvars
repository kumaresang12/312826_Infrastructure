# =============================================================================
# LiteLLM Test Environment Configuration
# =============================================================================
# Similar to production configuration for realistic testing.
# =============================================================================

# Environment Type
environment_type = "test"

# Replicas - 2 for HA testing
litellm_replicas = 2

# Resource Configuration - Production-like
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

# Database - Disabled for test
litellm_use_database = false
# litellm_database_url = "postgresql://user:password@aurora-host:5432/litellm"

# Redis - Disabled for test
litellm_use_redis = false
# litellm_redis_url = "redis://:password@redis-host:6379"

# HPA - Production-like autoscaling
litellm_hpa_enabled       = true
litellm_hpa_min_replicas  = 2
litellm_hpa_max_replicas  = 8
litellm_hpa_target_cpu    = 75
litellm_hpa_target_memory = 80

# PDB - Enabled for HA testing
litellm_pdb_enabled     = true
litellm_pdb_min_available = 1

# Ingress - Enabled with ALB
litellm_ingress_enabled = true
litellm_ingress_class   = "alb"
litellm_ingress_annotations = {
  "alb.ingress.kubernetes.io/scheme"      = "internal"
  "alb.ingress.kubernetes.io/target-type" = "ip"
}
