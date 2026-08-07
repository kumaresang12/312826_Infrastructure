# AWS Bedrock-focused model set.
# This file intentionally contains only litellm_model_list.

litellm_model_list = [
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
    model_name = "auto"
    litellm_params = {
      model = "auto_router/complexity_router"
      complexity_router_config = {
        tiers = {
          SIMPLE    = "bedrock-claude-haiku-4-5"
          MEDIUM    = "bedrock-claude-sonnet-4-5"
          COMPLEX   = "qwen.qwen3-next-80b-a3b"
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
