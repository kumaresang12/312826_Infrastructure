# Azure OpenAI/Azure AI focused model set.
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
    model_name = "auto"
    litellm_params = {
      model = "auto_router/complexity_router"
      complexity_router_config = {
        tiers = {
          SIMPLE    = "gpt-4o-mini"
          MEDIUM    = "gpt-4o"
          COMPLEX   = "gpt-5.2"
          REASONING = "gpt-5.5"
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
        complexity_router_default_model = "gpt-4o"
      }
    }
  }
]
