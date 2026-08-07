# Full canonical superset model set (all providers/aliases currently in use).
# This file intentionally contains only litellm_model_list.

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
    model_name = "gpt-5.5"
    litellm_params = {
      model       = "azure/gpt5_series/gpt-5.5"
      api_key     = "os.environ/AZURE_OPENAI_API_KEY"
      api_base    = "os.environ/AZURE_OPENAI_ENDPOINT"
      api_version = "2024-12-01-preview"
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
    model_name = "azure-claude-opus-4-7"
    litellm_params = {
      model    = "azure_ai/claude-opus-4-7"
      api_key  = "os.environ/AZURE_FOUNDRY_API_KEY"
      api_base = "os.environ/AZURE_FOUNDRY_ENDPOINT"
    }
  },
  {
    model_name = "azure-claude-opus-4-6"
    litellm_params = {
      model    = "azure_ai/claude-opus-4-6-sbx"
      api_key  = "os.environ/AZURE_CLAUDEOPUS46_API_KEY"
      api_base = "os.environ/AZURE_CLAUDEOPUS46_ENDPOINT"
    }
  },
  {
    model_name = "azure-claude-sonnet-4-5"
    litellm_params = {
      model    = "azure_ai/claude-sonnet-4-5"
      api_key  = "os.environ/AZURE_FOUNDRY_API_KEY"
      api_base = "os.environ/AZURE_FOUNDRY_ENDPOINT"
    }
  },
  {
    model_name = "azure-claude-sonnet-4-6"
    litellm_params = {
      model    = "azure_ai/claude-sonnet-4-6"
      api_key  = "os.environ/AZURE_FOUNDRY_API_KEY"
      api_base = "os.environ/AZURE_FOUNDRY_ENDPOINT"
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
    model_name = "azure-openai-text-embedding-3-small"
    litellm_params = {
      model       = "azure/text-embedding-3-small"
      api_key     = "os.environ/AZURE_OPENAI_API_KEY"
      api_base    = "os.environ/AZURE_OPENAI_ENDPOINT"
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
    model_name = "gemini-2.5-pro"
    litellm_params = {
      model            = "vertex_ai/gemini-2.5-pro"
      vertex_project   = "os.environ/VERTEX_AI_PROJECT_ID"
      vertex_location  = "global"
      vertex_credentials = {
        "type"                        = "os.environ/VERTEX_AI_TYPE"
        "project_id"                  = "os.environ/VERTEX_AI_PROJECT_ID"
        "private_key_id"              = "os.environ/VERTEX_AI_PRIVATE_KEY_ID"
        "private_key"                 = "os.environ/VERTEX_AI_PRIVATE_KEY"
        "client_email"                = "os.environ/VERTEX_AI_CLIENT_EMAIL"
        "client_id"                   = "os.environ/VERTEX_AI_CLIENT_ID"
        "auth_uri"                    = "os.environ/VERTEX_AI_AUTH_URI"
        "token_uri"                   = "os.environ/VERTEX_AI_TOKEN_URI"
        "auth_provider_x509_cert_url" = "os.environ/VERTEX_AI_AUTH_PROVIDER_X509_CERT_URL"
        "client_x509_cert_url"        = "os.environ/VERTEX_AI_CLIENT_X509_CERT_URL"
        "universe_domain"             = "os.environ/VERTEX_AI_UNIVERSE_DOMAIN"
      }
    }
  },
  {
    model_name = "vertex-gemini-3-pro-image"
    litellm_params = {
      model            = "vertex_ai/gemini-3-pro-image"
      vertex_project   = "os.environ/VERTEX_AI_PROJECT_ID"
      vertex_location  = "global"
      vertex_credentials = {
        "type"                        = "os.environ/VERTEX_AI_TYPE"
        "project_id"                  = "os.environ/VERTEX_AI_PROJECT_ID"
        "private_key_id"              = "os.environ/VERTEX_AI_PRIVATE_KEY_ID"
        "private_key"                 = "os.environ/VERTEX_AI_PRIVATE_KEY"
        "client_email"                = "os.environ/VERTEX_AI_CLIENT_EMAIL"
        "client_id"                   = "os.environ/VERTEX_AI_CLIENT_ID"
        "auth_uri"                    = "os.environ/VERTEX_AI_AUTH_URI"
        "token_uri"                   = "os.environ/VERTEX_AI_TOKEN_URI"
        "auth_provider_x509_cert_url" = "os.environ/VERTEX_AI_AUTH_PROVIDER_X509_CERT_URL"
        "client_x509_cert_url"        = "os.environ/VERTEX_AI_CLIENT_X509_CERT_URL"
        "universe_domain"             = "os.environ/VERTEX_AI_UNIVERSE_DOMAIN"
      }
    }
  },
  {
    model_name = "vertex-gemini-3.1-flash-lite"
    litellm_params = {
      model            = "vertex_ai/gemini-3.1-flash-lite"
      vertex_project   = "os.environ/VERTEX_AI_PROJECT_ID"
      vertex_location  = "global"
      vertex_credentials = {
        "type"                        = "os.environ/VERTEX_AI_TYPE"
        "project_id"                  = "os.environ/VERTEX_AI_PROJECT_ID"
        "private_key_id"              = "os.environ/VERTEX_AI_PRIVATE_KEY_ID"
        "private_key"                 = "os.environ/VERTEX_AI_PRIVATE_KEY"
        "client_email"                = "os.environ/VERTEX_AI_CLIENT_EMAIL"
        "client_id"                   = "os.environ/VERTEX_AI_CLIENT_ID"
        "auth_uri"                    = "os.environ/VERTEX_AI_AUTH_URI"
        "token_uri"                   = "os.environ/VERTEX_AI_TOKEN_URI"
        "auth_provider_x509_cert_url" = "os.environ/VERTEX_AI_AUTH_PROVIDER_X509_CERT_URL"
        "client_x509_cert_url"        = "os.environ/VERTEX_AI_CLIENT_X509_CERT_URL"
        "universe_domain"             = "os.environ/VERTEX_AI_UNIVERSE_DOMAIN"
      }
    }
  },
  {
    model_name = "vertex-gemini-3.1-flash-image-preview"
    litellm_params = {
      model            = "vertex_ai/gemini-3.1-flash-image-preview"
      vertex_project   = "os.environ/VERTEX_AI_PROJECT_ID"
      vertex_location  = "global"
      vertex_credentials = {
        "type"                        = "os.environ/VERTEX_AI_TYPE"
        "project_id"                  = "os.environ/VERTEX_AI_PROJECT_ID"
        "private_key_id"              = "os.environ/VERTEX_AI_PRIVATE_KEY_ID"
        "private_key"                 = "os.environ/VERTEX_AI_PRIVATE_KEY"
        "client_email"                = "os.environ/VERTEX_AI_CLIENT_EMAIL"
        "client_id"                   = "os.environ/VERTEX_AI_CLIENT_ID"
        "auth_uri"                    = "os.environ/VERTEX_AI_AUTH_URI"
        "token_uri"                   = "os.environ/VERTEX_AI_TOKEN_URI"
        "auth_provider_x509_cert_url" = "os.environ/VERTEX_AI_AUTH_PROVIDER_X509_CERT_URL"
        "client_x509_cert_url"        = "os.environ/VERTEX_AI_CLIENT_X509_CERT_URL"
        "universe_domain"             = "os.environ/VERTEX_AI_UNIVERSE_DOMAIN"
      }
    }
  },
  {
    model_name = "vertex-gemini-3.1-flash-image"
    litellm_params = {
      model            = "vertex_ai/gemini-3.1-flash-image"
      vertex_project   = "os.environ/VERTEX_AI_PROJECT_ID"
      vertex_location  = "global"
      vertex_credentials = {
        "type"                        = "os.environ/VERTEX_AI_TYPE"
        "project_id"                  = "os.environ/VERTEX_AI_PROJECT_ID"
        "private_key_id"              = "os.environ/VERTEX_AI_PRIVATE_KEY_ID"
        "private_key"                 = "os.environ/VERTEX_AI_PRIVATE_KEY"
        "client_email"                = "os.environ/VERTEX_AI_CLIENT_EMAIL"
        "client_id"                   = "os.environ/VERTEX_AI_CLIENT_ID"
        "auth_uri"                    = "os.environ/VERTEX_AI_AUTH_URI"
        "token_uri"                   = "os.environ/VERTEX_AI_TOKEN_URI"
        "auth_provider_x509_cert_url" = "os.environ/VERTEX_AI_AUTH_PROVIDER_X509_CERT_URL"
        "client_x509_cert_url"        = "os.environ/VERTEX_AI_CLIENT_X509_CERT_URL"
        "universe_domain"             = "os.environ/VERTEX_AI_UNIVERSE_DOMAIN"
      }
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
    model_name = "bedrock-amazon-nova-lite-v1"
    litellm_params = {
      model           = "bedrock/amazon.nova-lite-v1:0"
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
    model_name = "bedrock-claude-sonnet-4-5-us"
    litellm_params = {
      model           = "bedrock/us.anthropic.claude-sonnet-4-5-20250929-v1:0"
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
    model_name = "bedrock-claude-opus-4-5"
    litellm_params = {
      model           = "bedrock/global.anthropic.claude-opus-4-5-20251101-v1:0"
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
    model_name = "bedrock-claude-opus-4-7"
    litellm_params = {
      model           = "bedrock/global.anthropic.claude-opus-4-7"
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
    model_name = "cohere.embed-v4"
    litellm_params = {
      model           = "bedrock/cohere.embed-v4:0"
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
      api_base        = "os.environ/BEDROCK_MANTLE_ENDPOINT"
      aws_region_name = "us-east-2"
    }
  },
  {
    model_name = "bedrock-mantle-qwen.qwen3-next-80b-a3b-instruct"
    litellm_params = {
      model           = "bedrock_mantle/qwen.qwen3-next-80b-a3b-instruct"
      api_base        = "os.environ/BEDROCK_MANTLE_ENDPOINT"
      aws_region_name = "us-east-2"
    }
  },
  {
    model_name = "bedrock-mantle-openai.gpt-5.4"
    litellm_params = {
      model           = "bedrock_mantle/openai.gpt-5.4"
      api_base        = "os.environ/BEDROCK_MANTLE_OPENAI_ENDPOINT"
      aws_region_name = "us-east-2"
    }
  },
  {
    model_name = "bedrock-mantle-openai.gpt-5.5"
    litellm_params = {
      model           = "bedrock_mantle/openai.gpt-5.5"
      api_base        = "os.environ/BEDROCK_MANTLE_OPENAI_ENDPOINT"
      aws_region_name = "us-east-2"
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
          simple_medium     = 0.25
          medium_complex    = 0.50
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
