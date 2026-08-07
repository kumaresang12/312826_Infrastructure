# Vertex AI focused model set.
# This file intentionally contains only litellm_model_list.

litellm_model_list = [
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
    model_name = "auto"
    litellm_params = {
      model = "auto_router/complexity_router"
      complexity_router_config = {
        tiers = {
          SIMPLE    = "vertex-gemini-3.1-flash-lite"
          MEDIUM    = "vertex-gemini-3.1-flash-lite"
          COMPLEX   = "gemini-2.5-pro"
          REASONING = "gemini-2.5-pro"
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
        complexity_router_default_model = "vertex-gemini-3.1-flash-lite"
      }
    }
  }
]
