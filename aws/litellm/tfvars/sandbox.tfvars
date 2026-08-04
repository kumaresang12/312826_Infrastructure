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

# Database - External Aurora PostgreSQL
# Required for teams/keys persistence
# Credentials and URLs are read from SSM parameters created by the Aurora pipeline:
#   /{environment_name}/riai/aurora/cluster_endpoint
#   /{environment_name}/riai/aurora/port
#   /{environment_name}/riai/aurora/master_username
#   /{environment_name}/riai/aurora/master_password
litellm_database_mode = "external"

# Embedded PostgreSQL Resources - Not needed for external mode
# litellm_pg_resources = {
#   requests = {
#     memory = "256Mi"
#     cpu    = "50m"
#   }
#   limits = {
#     memory = "384Mi"
#     cpu    = "50m"
#   }
# }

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
  AZURE_FOUNDRY_OPENAI_API_KEY = { secret_name = "riai/sandbox/azure-foundry-openai-eastus2", secret_key = "api_key" }
  AZURE_FOUNDRY_OPENAI_ENDPOINT = { secret_name = "riai/sandbox/azure-foundry-openai-eastus2", secret_key = "endpoint" }
  AZURE_CLAUDEOPUS46_API_KEY = { secret_name = "riai/sandbox/azure-claudeopus46-v1", secret_key = "api_key" }
  AZURE_CLAUDEOPUS46_ENDPOINT = { secret_name = "riai/sandbox/azure-claudeopus46-v1", secret_key = "endpoint" }
  AZURE_FOUNDRY_API_KEY = { secret_name = "riai/sandbox/azure-foundry", secret_key = "api_key" }
  AZURE_FOUNDRY_ENDPOINT = { secret_name = "riai/sandbox/azure-foundry", secret_key = "endpoint" }
  AZURE_FOUNDRY_ANTHROPIC_API_KEY = { secret_name = "riai/sandbox/azure-foundry/anthropic", secret_key = "api_key" }
  AZURE_FOUNDRY_ANTHROPIC_ENDPOINT = { secret_name = "riai/sandbox/azure-foundry/anthropic", secret_key = "endpoint" }
  BEDROCK_MANTLE_OPENAI_API_KEY = { secret_name = "riai/sandbox/bedrock-mantle-openai", secret_key = "api_key" }
  BEDROCK_MANTLE_OPENAI_ENDPOINT = { secret_name = "riai/sandbox/bedrock-mantle-openai", secret_key = "endpoint" }
  BEDROCK_MANTLE_API_KEY = { secret_name = "riai/sandbox/bedrock-mantle", secret_key = "api_key" }
  BEDROCK_MANTLE_ENDPOINT = { secret_name = "riai/sandbox/bedrock-mantle", secret_key = "endpoint" }
  VERTEX_AI_TYPE = { secret_name = "riai/sandbox/gcp-vertex", secret_key = "type" }
  VERTEX_AI_PROJECT_ID = { secret_name = "riai/sandbox/gcp-vertex", secret_key = "project_id" }
  VERTEX_AI_PRIVATE_KEY_ID = { secret_name = "riai/sandbox/gcp-vertex", secret_key = "private_key_id" }
  VERTEX_AI_PRIVATE_KEY = { secret_name = "riai/sandbox/gcp-vertex", secret_key = "private_key" }
  VERTEX_AI_CLIENT_EMAIL = { secret_name = "riai/sandbox/gcp-vertex", secret_key = "client_email" }
  VERTEX_AI_CLIENT_ID = { secret_name = "riai/sandbox/gcp-vertex", secret_key = "client_id" }
  VERTEX_AI_AUTH_URI = { secret_name = "riai/sandbox/gcp-vertex", secret_key = "auth_uri" }
  VERTEX_AI_TOKEN_URI = { secret_name = "riai/sandbox/gcp-vertex", secret_key = "token_uri" }
  VERTEX_AI_AUTH_PROVIDER_X509_CERT_URL = { secret_name = "riai/sandbox/gcp-vertex", secret_key = "auth_provider_x509_cert_url" }
  VERTEX_AI_CLIENT_X509_CERT_URL = { secret_name = "riai/sandbox/gcp-vertex", secret_key = "client_x509_cert_url" }
  VERTEX_AI_UNIVERSE_DOMAIN = { secret_name = "riai/sandbox/gcp-vertex", secret_key = "universe_domain" }
}

# =============================================================================
# Model Configuration - Minimal set for sandbox
# =============================================================================
litellm_model_list = [
  {
    model_name = "azure-whisper"
    litellm_params = {
      model       = "azure/azure-whisper"
      api_key     = "os.environ/AZURE_FOUNDRY_OPENAI_API_KEY"
      api_base    = "os.environ/AZURE_FOUNDRY_OPENAI_ENDPOINT"
      api_version = "2024-02-15-preview"
    model_info = {
      mode = "audio_transcription"
    }
    }
  }, 
  {
    model_name = "gpt-5.2"
    litellm_params = {
      model       = "azure/gpt5_series/gpt-5.2"
      api_key     = "os.environ/AZURE_OPENAI_API_KEY"
      api_base    = "os.environ/AZURE_OPENAI_ENDPOINT"
      api_version = "2024-12-01-preview"
    }
  },
  {
    model_name = "azure-openai-text-embedding-ada-002"
    litellm_params = {
      model       = "azure/text-embedding-ada-002"
      api_key     = "os.environ/AZURE_OPENAI_API_KEY"
      api_base    = "os.environ/AZURE_OPENAI_ENDPOINT"
      api_version = "2024-02-01"
    }
  },
  {
    model_name = "gpt-image-2"
    litellm_params = {
      model       = "azure/gpt-image-2"
      api_key     = "os.environ/AZURE_FOUNDRY_OPENAI_API_KEY"
      api_base    = "os.environ/AZURE_FOUNDRY_OPENAI_ENDPOINT"
      api_version = "2024-02-01"
    }
  },
  {
    model_name = "azure-blackforest-flux-2-pro"
    litellm_params = {
      model       = "azure_ai/flux.2-pro"
      api_key     = "os.environ/AZURE_FOUNDRY_API_KEY"
      api_base    = "os.environ/AZURE_FOUNDRY_ENDPOINT"
      api_version = "2024-02-01"
    }
  },
  {
    model_name = "azure-openai-text-embedding-3-large"
    litellm_params = {
      model       = "azure/text-embedding-3-large"
      api_key     = "os.environ/AZURE_FOUNDRY_OPENAI_API_KEY"
      api_base    = "os.environ/AZURE_FOUNDRY_OPENAI_ENDPOINT"
      api_version = "2024-02-01"
    }
  },
  {
    model_name = "azure-openai-text-embedding-3-large"
    litellm_params = {
      model       = "azure/text-embedding-3-large"
      api_key     = "os.environ/AZURE_OPENAI_API_KEY"
      api_base    = "os.environ/AZURE_OPENAI_ENDPOINT"
      api_version = "2024-02-01"
    }
  },
  {
    model_name = "azure-claude-opus-4-7"
    litellm_params = {
      model       = "azure_ai/claude-opus-4-7"
      api_key     = "os.environ/AZURE_FOUNDRY_ANTHROPIC_API_KEY"
      api_base    = "os.environ/AZURE_FOUNDRY_ANTHROPIC_ENDPOINT"
    }
  },
  {
    model_name = "azure-claude-opus-4-6"
    litellm_params = {
      model       = "azure_ai/claude-opus-4-6-sbx"
      api_key     = "os.environ/AZURE_CLAUDEOPUS46_API_KEY"
      api_base    = "os.environ/AZURE_CLAUDEOPUS46_ENDPOINT"
    }
  },
  {
    model_name = "azure-claude-sonnet-4-5"
    litellm_params = {
      model       = "azure_ai/claude-sonnet-4-5"
      api_key     = "os.environ/AZURE_FOUNDRY_ANTHROPIC_API_KEY"
      api_base    = "os.environ/AZURE_FOUNDRY_ANTHROPIC_ENDPOINT"
    }
  },
  {
    model_name = "azure-claude-sonnet-4-6"
    litellm_params = {
      model       = "azure_ai/claude-sonnet-4-6"
      api_key     = "os.environ/AZURE_FOUNDRY_ANTHROPIC_API_KEY"
      api_base    = "os.environ/AZURE_FOUNDRY_ANTHROPIC_ENDPOINT"
    }
  },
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
    model_name = "gpt-5.5"
    litellm_params = {
      model       = "azure/gpt5_series/gpt-5.5"
      api_key     = "os.environ/AZURE_OPENAI_API_KEY"
      api_base    = "os.environ/AZURE_OPENAI_ENDPOINT"
      api_version = "2024-12-01-preview"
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
      model           = "bedrock/global.anthropic.claude-sonnet-4-5-20250929-v1:0"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "bedrock-claude-opus-4-5"
    litellm_params = {
      model           = "bedrock/global.anthropic.claude-opus-4-5-20251101-v1:0"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "bedrock-claude-sonnet-4-6"
    litellm_params = {
      model           = "bedrock/global.anthropic.claude-sonnet-4-6"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "bedrock-claude-opus-4-7"
    litellm_params = {
      model           = "bedrock/global.anthropic.claude-opus-4-7"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "bedrock-claude-sonnet-4-5-us"
    litellm_params = {
      model           = "bedrock/us.anthropic.claude-sonnet-4-5-20250929-v1:0"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "bedrock-claude-sonnet-4-6-us"
    litellm_params = {
      model           = "bedrock/us.anthropic.claude-sonnet-4-6"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "bedrock-claude-sonnet-5"
    litellm_params = {
      model           = "bedrock/global.anthropic.claude-sonnet-5"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "bedrock-claude-opus-4-5-us"
    litellm_params = {
      model           = "bedrock/us.anthropic.claude-opus-4-5-20251101-v1:0"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "bedrock-claude-opus-4-7-us"
    litellm_params = {
      model           = "bedrock/us.anthropic.claude-opus-4-7"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "bedrock-claude-opus-4-8"
    litellm_params = {
      model           = "bedrock/global.anthropic.claude-opus-4-8"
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
    model_name = "bedrock-qwen.qwen3-235b-a22b-2507"
    litellm_params = {
      model           = "bedrock/qwen.qwen3-235b-a22b-2507-v1:0"
      aws_region_name = "us-east-2"
    }
  },
  {
    model_name = "cohere.embed-multilingual-v3"
    litellm_params = {
      model           = "bedrock/cohere.embed-multilingual-v3"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "bedrock-amazon-titan-embed-text-v2"
    litellm_params = {
      model           = "bedrock/amazon.titan-embed-text-v2:0"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "bedrock-amazon-nova-2-multimodal-embeddings-v1"
    litellm_params = {
      model           = "bedrock/amazon.nova-2-multimodal-embeddings-v1:0"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "bedrock-writer-palmyra-x5-us"
    litellm_params = {
      model           = "bedrock/us.writer.palmyra-x5-v1:0"
      aws_region_name = "us-east-1"
    }
  },
  {
    model_name = "bedrock-mantle-openai.gpt-oss-120b"
    litellm_params = {
      model           = "bedrock_mantle/openai.gpt-oss-120b"
      api_base          = "os.environ/BEDROCK_MANTLE_ENDPOINT"
      aws_region_name = "us-east-2"
    }
  },
  {
    model_name = "bedrock-mantle-qwen.qwen3-next-80b-a3b-instruct"
    litellm_params = {
      model           = "bedrock_mantle/qwen.qwen3-next-80b-a3b-instruct"
      api_base          = "os.environ/BEDROCK_MANTLE_ENDPOINT"
      aws_region_name = "us-east-2"
    }
  },
  {
    model_name = "bedrock-mantle-openai.gpt-5.4"
    litellm_params = {
      model           = "bedrock_mantle/openai.gpt-5.4"
      api_base          = "os.environ/BEDROCK_MANTLE_OPENAI_ENDPOINT"
      aws_region_name = "us-east-2"
    }
  },
  {
    model_name = "bedrock-mantle-openai.gpt-5.5"
    litellm_params = {
      model           = "bedrock_mantle/openai.gpt-5.5"
      api_base          = "os.environ/BEDROCK_MANTLE_OPENAI_ENDPOINT"
      aws_region_name = "us-east-2"
    }
  },
  {
    model_name = "vertex-gemini-3.1-flash-lite"
    litellm_params = {
      model       = "vertex_ai/gemini-3.1-flash-lite"
      vertex_project     = "os.environ/VERTEX_AI_PROJECT_ID"
      vertex_location    = "global"
      vertex_credentials = {
          "type"= "os.environ/VERTEX_AI_TYPE",
          "project_id"= "os.environ/VERTEX_AI_PROJECT_ID",
          "private_key_id"= "os.environ/VERTEX_AI_PRIVATE_KEY_ID",
          "private_key"= "os.environ/VERTEX_AI_PRIVATE_KEY",
          "client_email"= "os.environ/VERTEX_AI_CLIENT_EMAIL",
          "client_id"= "os.environ/VERTEX_AI_CLIENT_ID",
          "auth_uri"= "os.environ/VERTEX_AI_AUTH_URI",
          "token_uri"= "os.environ/VERTEX_AI_TOKEN_URI",
          "auth_provider_x509_cert_url"= "os.environ/VERTEX_AI_AUTH_PROVIDER_X509_CERT_URL",
          "client_x509_cert_url"= "os.environ/VERTEX_AI_CLIENT_X509_CERT_URL",
          "universe_domain"= "os.environ/VERTEX_AI_UNIVERSE_DOMAIN"
        }
    }
  },
  {
    model_name = "vertex-gemini-3-pro-image"
    litellm_params = {
      model       = "vertex_ai/gemini-3-pro-image"
      vertex_project     = "os.environ/VERTEX_AI_PROJECT_ID"
      vertex_location    = "global"
      vertex_credentials = {
          "type"= "os.environ/VERTEX_AI_TYPE",
          "project_id"= "os.environ/VERTEX_AI_PROJECT_ID",
          "private_key_id"= "os.environ/VERTEX_AI_PRIVATE_KEY_ID",
          "private_key"= "os.environ/VERTEX_AI_PRIVATE_KEY",
          "client_email"= "os.environ/VERTEX_AI_CLIENT_EMAIL",
          "client_id"= "os.environ/VERTEX_AI_CLIENT_ID",
          "auth_uri"= "os.environ/VERTEX_AI_AUTH_URI",
          "token_uri"= "os.environ/VERTEX_AI_TOKEN_URI",
          "auth_provider_x509_cert_url"= "os.environ/VERTEX_AI_AUTH_PROVIDER_X509_CERT_URL",
          "client_x509_cert_url"= "os.environ/VERTEX_AI_CLIENT_X509_CERT_URL",
          "universe_domain"= "os.environ/VERTEX_AI_UNIVERSE_DOMAIN"
        }
    }
  },
  {
    model_name = "vertex-gemini-3.1-flash-image-preview"
    litellm_params = {
      model       = "vertex_ai/gemini-3.1-flash-image-preview"
      vertex_project     = "os.environ/VERTEX_AI_PROJECT_ID"
      vertex_location    = "global"
      vertex_credentials = {
          "type"= "os.environ/VERTEX_AI_TYPE",
          "project_id"= "os.environ/VERTEX_AI_PROJECT_ID",
          "private_key_id"= "os.environ/VERTEX_AI_PRIVATE_KEY_ID",
          "private_key"= "os.environ/VERTEX_AI_PRIVATE_KEY",
          "client_email"= "os.environ/VERTEX_AI_CLIENT_EMAIL",
          "client_id"= "os.environ/VERTEX_AI_CLIENT_ID",
          "auth_uri"= "os.environ/VERTEX_AI_AUTH_URI",
          "token_uri"= "os.environ/VERTEX_AI_TOKEN_URI",
          "auth_provider_x509_cert_url"= "os.environ/VERTEX_AI_AUTH_PROVIDER_X509_CERT_URL",
          "client_x509_cert_url"= "os.environ/VERTEX_AI_CLIENT_X509_CERT_URL",
          "universe_domain"= "os.environ/VERTEX_AI_UNIVERSE_DOMAIN"
        }
    }
  },
  {
    model_name = "vertex-gemini-3.1-flash-image"
    litellm_params = {
      model       = "vertex_ai/gemini-3.1-flash-image"
      vertex_project     = "os.environ/VERTEX_AI_PROJECT_ID"
      vertex_location    = "global"
      vertex_credentials = {
          "type"= "os.environ/VERTEX_AI_TYPE",
          "project_id"= "os.environ/VERTEX_AI_PROJECT_ID",
          "private_key_id"= "os.environ/VERTEX_AI_PRIVATE_KEY_ID",
          "private_key"= "os.environ/VERTEX_AI_PRIVATE_KEY",
          "client_email"= "os.environ/VERTEX_AI_CLIENT_EMAIL",
          "client_id"= "os.environ/VERTEX_AI_CLIENT_ID",
          "auth_uri"= "os.environ/VERTEX_AI_AUTH_URI",
          "token_uri"= "os.environ/VERTEX_AI_TOKEN_URI",
          "auth_provider_x509_cert_url"= "os.environ/VERTEX_AI_AUTH_PROVIDER_X509_CERT_URL",
          "client_x509_cert_url"= "os.environ/VERTEX_AI_CLIENT_X509_CERT_URL",
          "universe_domain"= "os.environ/VERTEX_AI_UNIVERSE_DOMAIN"
        }
    }
  },  
  {
    model_name = "auto"
    litellm_params = {
      model = "auto_router/complexity_router"
      complexity_router_config = {
        tiers = {
          SIMPLE    = "vertex-gemini-3.1-flash-lite"
          MEDIUM    = "bedrock-claude-sonnet-4-5"
          COMPLEX   = "gpt-5.5"
          REASONING = "bedrock-claude-opus-4-7"
        }
        tier_boundaries = {
          simple_medium    = 0.25
          medium_complex   = 0.50
          complex_reasoning = 0.75
        }
        dimension_weights = {
          tokenCount         = 0.10
          codePresence       = 0.30
          reasoningMarkers   = 0.27
          technicalTerms     = 0.25
          simpleIndicators   = 0.05
          multiStepPatterns  = 0.02
          questionComplexity = 0.01
        }
        complexity_router_default_model = "bedrock-claude-sonnet-4-5"
      }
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
  # Enterprise Memory
  {
    team_id    = "em-tenant1"
    team_alias = "em-tenant1"
  },
  {
    team_id    = "em-tenant2"
    team_alias = "em-tenant2"
  },
  # Intelligent Hub
  {
    team_id    = "ih-tenant1"
    team_alias = "ih-tenant1"
  },
  {
    team_id    = "ih-tenant2"
    team_alias = "ih-tenant2"
  },
  # Canvas
  {
    team_id    = "canvas-tenant1"
    team_alias = "canvas-tenant1"
  },
  {
    team_id    = "canvas-tenant2"
    team_alias = "canvas-tenant2"
  },
  # Tools
  {
    team_id    = "tools-tenant1"
    team_alias = "tools-tenant1"
  },
  {
    team_id    = "tools-tenant2"
    team_alias = "tools-tenant2"
  },
  # UMP
  {
    team_id    = "ump-tenant1"
    team_alias = "ump-tenant1"
  },
  {
    team_id    = "ump-tenant2"
    team_alias = "ump-tenant2"
  },
  # Marketplace
  {
    team_id    = "mkp-tenant1"
    team_alias = "mkp-tenant1"
  },
  {
    team_id    = "mkp-tenant2"
    team_alias = "mkp-tenant2"
  },
  # Talent Acquisition
  {
    team_id    = "ta-tenant1"
    team_alias = "ta-tenant1"
  },
  {
    team_id    = "ta-tenant2"
    team_alias = "ta-tenant2"
  },
]

litellm_keys = [
  # Enterprise Memory
  {
    key_alias = "key-em-tenant1"
    team_id   = "em-tenant1"
    user_id   = "default_user_id"
  },
  {
    key_alias = "key-em-tenant2"
    team_id   = "em-tenant2"
    user_id   = "default_user_id"
  },
  # Intelligent Hub
  {
    key_alias = "key-ih-tenant1"
    team_id   = "ih-tenant1"
    user_id   = "default_user_id"
  },
  {
    key_alias = "key-ih-tenant2"
    team_id   = "ih-tenant2"
    user_id   = "default_user_id"
  },
  # Canvas
  {
    key_alias = "key-canvas-tenant1"
    team_id   = "canvas-tenant1"
    user_id   = "default_user_id"
  },
  {
    key_alias = "key-canvas-tenant2"
    team_id   = "canvas-tenant2"
    user_id   = "default_user_id"
  },
  # Tools
  {
    key_alias = "key-tools-tenant1"
    team_id   = "tools-tenant1"
    user_id   = "default_user_id"
  },
  {
    key_alias = "key-tools-tenant2"
    team_id   = "tools-tenant2"
    user_id   = "default_user_id"
  },
  # UMP
  {
    key_alias = "key-ump-tenant1"
    team_id   = "ump-tenant1"
    user_id   = "default_user_id"
  },
  {
    key_alias = "key-ump-tenant2"
    team_id   = "ump-tenant2"
    user_id   = "default_user_id"
  },
  # Marketplace
  {
    key_alias = "key-mkp-tenant1"
    team_id   = "mkp-tenant1"
    user_id   = "default_user_id"
  },
  {
    key_alias = "key-mkp-tenant2"
    team_id   = "mkp-tenant2"
    user_id   = "default_user_id"
  },
  # Talent Acquisition
  {
    key_alias = "key-ta-tenant1"
    team_id   = "ta-tenant1"
    user_id   = "default_user_id"
  },
  {
    key_alias = "key-ta-tenant2"
    team_id   = "ta-tenant2"
    user_id   = "default_user_id"
  },
]

# =============================================================================
# MCP Servers Configuration
# =============================================================================
# MCP (Model Context Protocol) servers provide additional tools to LLMs.
# API keys are stored in AWS Secrets Manager and injected as env vars.
# =============================================================================

litellm_mcp_secrets = {
  POLLINATIONS_API_KEY     = { secret_name = "riai/sandbox/pollinations-api-key" }
  TAVILY_API_KEY           = { secret_name = "riai/sandbox/tavily-api-key" }
  PINKFISH_CLIENT_ID       = { secret_name = "riai/sandbox/pinkfish", secret_key = "client_id" }
  PINKFISH_CLIENT_SECRET   = { secret_name = "riai/sandbox/pinkfish", secret_key = "client_secret" }
  PINKFISH_SCOPE           = { secret_name = "riai/sandbox/pinkfish", secret_key = "scope" }
  PINKFISH_ORG_ID          = { secret_name = "riai/sandbox/pinkfish", secret_key = "org_id" }
  PINKFISH_SERVER          = { secret_name = "riai/sandbox/pinkfish", secret_key = "server" }
  PINKFISH_SALESFORCE_PCID = { secret_name = "riai/sandbox/pinkfish", secret_key = "salesforce_pcid" }
  PINKFISH_EXCEL_PCID      = { secret_name = "riai/sandbox/pinkfish", secret_key = "excel_pcid" }
  PARALLEL_AI_SEARCH_KEY   = { secret_name = "riai/sandbox/parallel.ai/search", secret_key = "api_key" }
}

litellm_mcp_servers = {
  umappollination = {
    alias       = "umappollination"
    transport   = "stdio"
    command     = "node"
    args        = ["/usr/local/lib/node_modules/@pollinations/model-context-protocol/pollinations-mcp.js"]
    env = {
      POLLINATIONS_API_KEY = "os.environ/POLLINATIONS_API_KEY"
    }
    description = "Pollinations AI image generation MCP server"
  }
  umaptavily = {
    alias       = "umaptavily"
    transport   = "stdio"
    command     = "node"
    args        = ["/usr/local/lib/node_modules/tavily-mcp/build/index.js"]
    env = {
      TAVILY_API_KEY = "os.environ/TAVILY_API_KEY"
    }
    description = "Tavily web search MCP server"
  }
  umapfetch = {
    alias       = "umapfetch"
    transport   = "stdio"
    command     = "/app/.venv/bin/python"
    args        = ["-m", "mcp_server_fetch"]
    env = {
      PYTHONIOENCODING = "utf-8"
    }
    description = "Fetch MCP server for web content retrieval"
  }
  umapskills = {
    alias       = "umapskills"
    transport   = "stdio"
    command     = "/app/.venv/bin/skillz"
    args        = ["/app/.skillz"]
    env         = {}
    description = "Skillz MCP server"
  }
  pinkfish_excel = {
    alias          = "pinkfish_excel"
    transport      = "http"
    url            = "https://mcp.app.pinkfish.ai/microsoft-excel"
    auth_type      = "oauth2"
    oauth2_flow    = "client_credentials"
    client_id      = "os.environ/PINKFISH_CLIENT_ID"
    client_secret  = "os.environ/PINKFISH_CLIENT_SECRET"
    token_url      = "https://app-api.app.pinkfish.ai/oauth/token"
    scopes         = ["org:133738997602"]
    static_headers = {
      "X-Selected-Org" = "133738997602"
    }
    mcp_info = {
      "allow_all_keys" = true
    }
    description = "Pinkfish Excel MCP server"
  },
  pinkfish_web_search = {
    alias          = "pinkfish_web_search"
    transport      = "http"
    url            = "https://mcp.app.pinkfish.ai/web-search"
    auth_type      = "oauth2"
    oauth2_flow    = "client_credentials"
    client_id      = "os.environ/PINKFISH_CLIENT_ID"
    client_secret  = "os.environ/PINKFISH_CLIENT_SECRET"
    token_url      = "https://app-api.app.pinkfish.ai/oauth/token"
    scopes         = ["org:133738997602"]
    static_headers = {
      "X-Selected-Org" = "133738997602"
    }
    mcp_info = {
      "allow_all_keys" = true
    }
    description = "Pinkfish Web Search MCP server"
  },
  pinkfish_web_scraping = {
    alias          = "pinkfish_web_scraping"
    transport      = "http"
    url            = "https://mcp.app.pinkfish.ai/web-scraping"
    auth_type      = "oauth2"
    oauth2_flow    = "client_credentials"
    client_id      = "os.environ/PINKFISH_CLIENT_ID"
    client_secret  = "os.environ/PINKFISH_CLIENT_SECRET"
    token_url      = "https://app-api.app.pinkfish.ai/oauth/token"
    scopes         = ["org:133738997602"]
    static_headers = {
      "X-Selected-Org" = "133738997602"
    }
    mcp_info = {
      "allow_all_keys" = true
    }
    description = "Pinkfish Web Scraping MCP server"
  },
  pinkfish_salesforce = {
    alias          = "pinkfish_salesforce"
    transport      = "http"
    url            = "https://mcp.app.pinkfish.ai/salesforce"
    auth_type      = "oauth2"
    oauth2_flow    = "client_credentials"
    client_id      = "os.environ/PINKFISH_CLIENT_ID"
    client_secret  = "os.environ/PINKFISH_CLIENT_SECRET"
    token_url      = "https://app-api.app.pinkfish.ai/oauth/token"
    scopes         = ["org:133738997602"]
    static_headers = {
      "X-Selected-Org" = "133738997602"
    }
    mcp_info = {
      "allow_all_keys" = true
    }
    description = "Pinkfish Salesforce MCP server"
  },
  pinkfish_sidekick = {
    alias          = "pinkfish_sidekick"
    transport      = "http"
    url            = "https://mcp.app.pinkfish.ai/pinkfish-sidekick"
    auth_type      = "oauth2"
    oauth2_flow    = "client_credentials"
    client_id      = "os.environ/PINKFISH_CLIENT_ID"
    client_secret  = "os.environ/PINKFISH_CLIENT_SECRET"
    token_url      = "https://app-api.app.pinkfish.ai/oauth/token"
    scopes         = ["org:133738997602"]
    static_headers = {
      "X-Selected-Org" = "133738997602"
    }
    mcp_info = {
      "allow_all_keys" = true
    }
    description = "Pinkfish Sidekick MCP server"
  },
  parallel_ai_search = {
    alias          = "parallel_ai_search"
    transport      = "http"
    url            = "https://search.parallel.ai/mcp"
    auth_type      = "bearer_token"
    auth_value     = "os.environ/PARALLEL_AI_SEARCH_KEY"
    description = "Parallel.ai Search MCP server"
  }
}

# Ingress - Enabled with ALB
litellm_ingress_enabled = true
litellm_ingress_class   = "alb"
litellm_ingress_annotations = {
  "alb.ingress.kubernetes.io/scheme"      = "internal"
  "alb.ingress.kubernetes.io/target-type" = "ip"
}
