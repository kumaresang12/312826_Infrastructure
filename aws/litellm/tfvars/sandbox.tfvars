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
    memory = "2048Mi"
    cpu    = "50m"
  }
  limits = {
    memory = "2304Mi"
    cpu    = "2"
  }
}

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
}

# =============================================================================
# Model Configuration - Minimal set for sandbox
# =============================================================================
litellm_model_list = [
  {
    model_name = "bedrock-claude-haiku-4-5"
    litellm_params = {
      model           = "bedrock/us.anthropic.claude-haiku-4-5-20251001-v1:0"
      aws_region_name = "us-east-1"
    }
  }
]

# =============================================================================
# LiteLLM Teams & API Keys
# =============================================================================
# Teams: <product>-tenant1, <product>-tenant2  (products: em, ih, canvas, tools)
# Keys:  key-<product>-tenant1, key-<product>-tenant2
#
# Key values are auto-generated and stored in SSM at:
#   /{environment}/riai/litellm/keys/{key_alias}
# =============================================================================

litellm_teams = [
  {
    team_id    = "example-team"
    team_alias = "example-team"
  }
]

litellm_keys = [
  {
    key_alias = "key-example"
    team_id   = "example-team"
    user_id   = "default_user_id"
  }
]

# =============================================================================
# MCP Servers Configuration
# =============================================================================
# MCP (Model Context Protocol) servers provide additional tools to LLMs.
# API keys are stored in AWS Secrets Manager and injected as env vars.
# =============================================================================

litellm_mcp_secrets = {
}

litellm_mcp_servers = {
}

# Ingress - Enabled with ALB
litellm_ingress_enabled = true
litellm_ingress_class   = "alb"
litellm_ingress_annotations = {
  "alb.ingress.kubernetes.io/scheme"      = "internal"
  "alb.ingress.kubernetes.io/target-type" = "ip"
}
