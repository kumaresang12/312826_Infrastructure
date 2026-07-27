# =============================================================================
# AWS Configuration
# =============================================================================

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment_name" {
  description = "Environment name used for SSM parameter paths (e.g., devops18, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, staging, production)"
  type        = string
  default     = "sandbox"
}

variable "eks_cluster_name" {
  description = "EKS Cluster name - if empty, read from SSM"
  type        = string
  default     = ""
}

variable "domain_name" {
  description = "Domain name for the environment (optional, for ingress)"
  type        = string
  default     = ""
}

variable "url_subdomain" {
  description = <<-EOT
    Subdomain for the external URL (optional).
    If empty, uses environment_name.
    
    Use this to decouple the external URL from the internal environment name:
    - environment_name = "devops20"     (for SSM paths, AWS resources, tags)
    - url_subdomain    = "devops20-bg"  (for external URLs only)
    
    Example: With url_subdomain="devops20-bg" and domain_name="reinventionai.accenture.com",
    the external URL becomes: https://devops20-bg.reinventionai.accenture.com/litellm/ui
  EOT
  type        = string
  default     = ""
}

# =============================================================================
# LiteLLM Configuration
# =============================================================================

variable "litellm_namespace" {
  description = "Kubernetes namespace for LiteLLM"
  type        = string
  default     = "litellm"
}

variable "create_namespace" {
  description = "Create the namespace if it doesn't exist"
  type        = bool
  default     = true
}

variable "litellm_release_name" {
  description = "Helm release name for LiteLLM"
  type        = string
  default     = "litellm"
}
variable "litellm_wait_for_deployment" {
  description = "Wait for Helm release to become healthy before marking as complete. Set to false only for troubleshooting."
  type        = bool
  default     = true
}
variable "litellm_chart_version" {
  description = "Helm chart version for LiteLLM (empty = latest)"
  type        = string
  default     = ""
}

variable "litellm_image_repository" {
  description = <<-EOT
    Docker image repository for LiteLLM.
    - Empty (default): Uses official ghcr.io/berriai/litellm image
    - Custom: Use ECR repository (e.g., 123456789.dkr.ecr.eu-west-1.amazonaws.com/reinvention-ai/litellm-custom)
    
    To use the custom image with MCP dependencies pre-installed:
    1. Run the build_litellm_image.yml workflow to build and push the image
    2. Set this variable to the ECR repository URI
    3. Set litellm_image_tag to the desired tag (e.g., main-20240101-abc123)
  EOT
  type        = string
  default     = ""
}

variable "litellm_image_tag" {
  description = "LiteLLM Docker image tag"
  type        = string
  default     = "main-latest"
}

variable "litellm_image_pull_policy" {
  description = "Image pull policy (Always, IfNotPresent, Never). Use Always for mutable tags like main-latest."
  type        = string
  default     = "Always"
}

variable "litellm_replicas" {
  description = "Number of LiteLLM replicas"
  type        = number
  default     = 1
}

# =============================================================================
# LiteLLM Authentication
# =============================================================================

variable "litellm_master_key" {
  description = "LiteLLM master key for admin API access (if empty, auto-generated)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "litellm_ui_username" {
  description = "Username for LiteLLM Admin UI (if empty, auto-generated). See: https://docs.litellm.ai/docs/proxy/ui"
  type        = string
  default     = ""
  sensitive   = true
}

variable "litellm_ui_password" {
  description = "Password for LiteLLM Admin UI (if empty, auto-generated)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "store_credentials_in_ssm" {
  description = "Store LiteLLM credentials in SSM Parameter Store"
  type        = bool
  default     = true
}

# =============================================================================
# LiteLLM Database Configuration
# =============================================================================

variable "litellm_database_mode" {
  description = <<-EOT
    Database mode for LiteLLM persistence:
    - "none"     : No database, in-memory only (ephemeral, loses data on restart)
    - "embedded" : Use Helm chart's built-in PostgreSQL (simple, for dev/test)
    - "external" : Use external PostgreSQL (Aurora) - recommended for production
  EOT
  type        = string
  default     = "embedded"

  validation {
    condition     = contains(["none", "embedded", "external"], var.litellm_database_mode)
    error_message = "litellm_database_mode must be one of: none, embedded, external"
  }
}

variable "litellm_use_database" {
  description = "DEPRECATED: Use litellm_database_mode instead. Kept for backward compatibility."
  type        = bool
  default     = false
}

variable "litellm_database_url" {
  description = "PostgreSQL connection URL for external mode (if empty, read from SSM)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "litellm_database_name" {
  description = "Name of the database to create in Aurora for LiteLLM (only used with external mode)"
  type        = string
  default     = "litellm"
}

variable "litellm_db_init_image" {
  description = "Docker image for database initialization job (must include psql client)"
  type        = string
  default     = "postgres:15-alpine"
}

variable "litellm_db_init_job_ttl_seconds" {
  description = "Time to live for completed database init job (in seconds)"
  type        = number
  default     = 300
}

# =============================================================================
# LiteLLM Model Configuration
# =============================================================================

variable "litellm_model_list" {
  description = "List of LLM models to configure. litellm_params supports provider-specific fields (e.g., aws_region for Bedrock, api_version for Azure, complexity_router_config for auto routing)."
  type        = any
  default     = []

  validation {
    condition = alltrue([
      for m in var.litellm_model_list : (
        lookup(m, "model_name", null) != null &&
        lookup(m, "litellm_params", null) != null
      )
    ])
    error_message = "Each model must have 'model_name' and 'litellm_params' attributes."
  }
}

variable "litellm_config_yaml" {
  description = "Complete LiteLLM configuration as YAML string (overrides model_list if set)"
  type        = string
  default     = ""
}

variable "litellm_extra_env" {
  description = "Additional environment variables for LiteLLM"
  type        = map(string)
  default     = {}
}

variable "litellm_use_redis" {
  description = "Enable Redis connection for caching and rate limiting"
  type        = bool
  default     = false
}

variable "litellm_redis_url" {
  description = "Redis connection URL (if empty and use_redis=true, read from SSM). Format: redis://:password@host:port"
  type        = string
  default     = ""
  sensitive   = true
}

# =============================================================================
# LiteLLM Resources
# =============================================================================

variable "litellm_resources" {
  description = "Resource limits and requests for LiteLLM"
  type = object({
    requests = object({
      memory = string
      cpu    = string
    })
    limits = object({
      memory = string
      cpu    = string
    })
  })
  default = {
    requests = {
      memory = "512Mi"
      cpu    = "250m"
    }
    limits = {
      memory = "2Gi"
      cpu    = "1000m"
    }
  }
}

variable "litellm_pg_resources" {
  description = "Resource limits and requests for embedded PostgreSQL"
  type = object({
    requests = object({
      memory = string
      cpu    = string
    })
    limits = object({
      memory = string
      cpu    = string
    })
  })
  default = {
    requests = {
      memory = "256Mi"
      cpu    = "50m"
    }
    limits = {
      memory = "384Mi"
      cpu    = "50m"
    }
  }
}

# =============================================================================
# LiteLLM Service Configuration
# =============================================================================

variable "litellm_service_type" {
  description = "Kubernetes service type for LiteLLM (ClusterIP, NodePort, LoadBalancer)"
  type        = string
  default     = "ClusterIP"
}

variable "litellm_service_port" {
  description = "LiteLLM service port"
  type        = number
  default     = 4000
}

variable "litellm_service_annotations" {
  description = "Annotations for the LiteLLM service"
  type        = map(string)
  default     = {}
}

variable "litellm_service_account_name" {
  description = "Service account name for LiteLLM pods (empty = default, or 'litellm' when IRSA is enabled)"
  type        = string
  default     = ""
}

# =============================================================================
# IRSA and Model Secrets Configuration
# =============================================================================

variable "enable_irsa" {
  description = <<-EOT
    Enable IRSA (IAM Roles for Service Accounts) for LiteLLM pods.
    When enabled, creates an IAM role and Kubernetes ServiceAccount that allows
    the pod to assume AWS credentials. Required for:
    - AWS Bedrock models (no API keys needed, just IAM permissions)
    - AWS Secrets Manager access (optional, for runtime secret retrieval)
    
    Prerequisites: EKS OIDC provider must be configured (Foundation pipeline).
  EOT
  type        = bool
  default     = false
}

variable "enable_bedrock" {
  description = "Grant LiteLLM pods permission to invoke AWS Bedrock models via IRSA. Requires enable_irsa = true."
  type        = bool
  default     = false

  validation {
    condition     = (!var.enable_bedrock) || var.enable_irsa
    error_message = "enable_bedrock = true requires enable_irsa = true so that Bedrock IRSA permissions can be provisioned."
  }
}

variable "litellm_model_secrets" {
  description = <<-EOT
    Map of environment variable names to AWS Secrets Manager secret references.
    These secrets are read at Terraform apply time and injected as env vars
    into the LiteLLM pods. Models in litellm_model_list can then reference
    them via os.environ/VAR_NAME.

    SECURITY WARNING:
    - The resolved secret values will typically be stored in Terraform state and may
      also appear in rendered Helm/Kubernetes manifests, even when set via
      set_sensitive or other "sensitive" mechanisms.
    - Do NOT use this variable if you must avoid secret values being persisted in
      Terraform state or in Helm release history.

    When you need to keep secrets out of Terraform state, prefer runtime secret
    mechanisms such as:
    - Kubernetes External Secrets operators (e.g., external-secrets)
    - CSI secret store drivers
    - Kubernetes Secret resources managed outside this Terraform module

    Supports two formats:
    - Plain text secrets: { OPENAI_API_KEY = { secret_name = "riai/openai-api-key" } }
    - JSON secrets: { AZURE_API_KEY = { secret_name = "riai/azure-creds", secret_key = "api_key" } }

    Example:
    litellm_model_secrets = {
      OPENAI_API_KEY    = { secret_name = "riai/dev/openai-api-key" }
      ANTHROPIC_API_KEY = { secret_name = "riai/dev/anthropic-api-key" }
      AZURE_API_KEY     = { secret_name = "riai/dev/azure-openai", secret_key = "api_key" }
      AZURE_API_BASE    = { secret_name = "riai/dev/azure-openai", secret_key = "endpoint" }
    }
  EOT
  type = map(object({
    secret_name = string
    secret_key  = optional(string, "")
  }))
  default = {}
}

# =============================================================================
# LiteLLM Ingress Configuration
# =============================================================================

variable "litellm_ingress_enabled" {
  description = "Enable ingress for external access"
  type        = bool
  default     = false
}

variable "litellm_ingress_class" {
  description = "Ingress class name"
  type        = string
  default     = "alb"
}

variable "litellm_ingress_host" {
  description = "Ingress hostname. Optional for ALB path-based routing (catch-all); required when litellm_ingress_tls_enabled = true."
  type        = string
  default     = ""
}

variable "litellm_ingress_path" {
  description = "Ingress path"
  type        = string
  default     = "/"
}

variable "litellm_ingress_tls_enabled" {
  description = "Enable TLS for ingress"
  type        = bool
  default     = false

  validation {
    condition     = !var.litellm_ingress_tls_enabled || var.litellm_ingress_host != ""
    error_message = "litellm_ingress_host must be set when litellm_ingress_tls_enabled = true."
  }
}

variable "litellm_ingress_tls_secret" {
  description = "TLS secret name for ingress"
  type        = string
  default     = ""
}

variable "litellm_ingress_annotations" {
  description = "Additional ingress annotations"
  type        = map(string)
  default     = {}
}

# =============================================================================
# LiteLLM Autoscaling Configuration
# =============================================================================

variable "litellm_hpa_enabled" {
  description = "Enable Horizontal Pod Autoscaler"
  type        = bool
  default     = false
}

variable "litellm_hpa_min_replicas" {
  description = "Minimum number of replicas for HPA"
  type        = number
  default     = 1
}

variable "litellm_hpa_max_replicas" {
  description = "Maximum number of replicas for HPA"
  type        = number
  default     = 10
}

variable "litellm_hpa_target_cpu" {
  description = "Target CPU utilization percentage for HPA"
  type        = number
  default     = 80
}

variable "litellm_hpa_target_memory" {
  description = "Target memory utilization percentage for HPA"
  type        = number
  default     = 80
}

# =============================================================================
# LiteLLM Pod Disruption Budget
# =============================================================================

variable "litellm_pdb_enabled" {
  description = "Enable Pod Disruption Budget"
  type        = bool
  default     = false
}

variable "litellm_pdb_min_available" {
  description = "Minimum available pods for PDB"
  type        = number
  default     = 1
}

# =============================================================================
# ALB Integration Configuration
# =============================================================================

variable "enable_alb_integration" {
  description = "Enable ALB integration for external access to LiteLLM UI"
  type        = bool
  default     = false
}

variable "alb_listener_rule_priority" {
  description = "Priority for the LiteLLM ALB listener rule (see docs/ALB-LISTENER-PRIORITIES.md)"
  type        = number
  default     = 130
}

variable "litellm_alb_path_pattern" {
  description = "Path pattern for ALB listener rule (e.g., /litellm)"
  type        = string
  default     = "/litellm"
}

variable "litellm_root_path" {
  description = <<-EOT
    Root path for LiteLLM when running behind a reverse proxy with path prefix.
    This sets the FastAPI ROOT_PATH so the UI and API work correctly.
    Should match litellm_alb_path_pattern (e.g., /litellm).
    See: https://docs.litellm.ai/docs/proxy/deploy#running-behind-a-reverse-proxy
  EOT
  type        = string
  default     = ""
}

variable "litellm_health_check_path" {
  description = "Health check path for LiteLLM target group (relative to root_path)"
  type        = string
  default     = "/health/readiness"
}

variable "litellm_health_check_interval" {
  description = "Health check interval in seconds"
  type        = number
  default     = 30
}

variable "litellm_health_check_timeout" {
  description = "Health check timeout in seconds"
  type        = number
  default     = 5
}

# =============================================================================
# NGINX Ingress Configuration (for sub-path deployments)
# =============================================================================

variable "use_nginx_ingress" {
  description = <<-EOT
    Use nginx-ingress for path rewriting instead of direct ALB routing.
    Required for sub-path deployments (e.g., /litellm/*) because ALB cannot
    strip path prefixes. nginx-ingress rewrites /litellm/(.*)s to /$1.
    
    Direct mode (false): ALB -> LiteLLM NodePort (no path rewriting)
    Nginx mode (true):   ALB -> nginx-ingress -> LiteLLM (with path rewriting)
  EOT
  type        = bool
  default     = true
}

variable "nginx_ingress_class_name" {
  description = "Ingress class name for nginx-ingress controller"
  type        = string
  default     = "nginx"
}

# =============================================================================
# LiteLLM Scheduling
# =============================================================================

variable "litellm_tolerations" {
  description = "Tolerations for LiteLLM pods"
  type = list(object({
    key      = string
    operator = string
    value    = optional(string)
    effect   = string
  }))
  default = []
}

variable "litellm_node_affinity" {
  description = "Node affinity for LiteLLM pods"
  type = list(object({
    key      = string
    operator = string
    values   = list(string)
  }))
  default = []
}

variable "litellm_image_pull_secrets" {
  description = "Image pull secrets for LiteLLM pods"
  type        = list(string)
  default     = []
}

# =============================================================================
# Tagging
# =============================================================================

variable "tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}

variable "client_id" {
  description = "Client identifier for resource tagging"
  type        = string
  default     = ""
}

variable "product" {
  description = "Product name for resource tagging"
  type        = string
  default     = ""
}

variable "owner" {
  description = "Owner for resource tagging"
  type        = string
  default     = ""
}

variable "managed_by" {
  description = "Managed by for resource tagging"
  type        = string
  default     = "opentofu"
}

# =============================================================================
# LiteLLM Teams & API Keys
# =============================================================================

variable "litellm_teams" {
  description = <<-EOT
    LiteLLM teams to provision via the Admin API after deployment.
    Teams group API keys and enforce shared budgets and model access.

    Example:
    litellm_teams = [
      {
        team_id    = "engineering"
        team_alias = "eng-team"
        models     = ["gpt-4", "gpt-3.5-turbo"]
        budget     = 100
      }
    ]
  EOT
  type = list(object({
    team_id    = string
    team_alias = optional(string, "")
    models     = optional(list(string), [])
    budget     = optional(number, null)
  }))
  default = []
}

variable "litellm_keys" {
  description = <<-EOT
    LiteLLM API keys to provision via the Admin API after deployment.
    Key values are auto-generated (sk-<random>) and stored in SSM at:
      /{environment}/riai/litellm/keys/{key_alias}

    Example:
    litellm_keys = [
      {
        key_alias = "eng-key-1"
        team_id   = "engineering"
        models    = ["gpt-4"]
        budget    = 50
      }
    ]
  EOT
  type = list(object({
    key_alias = string
    team_id   = optional(string, "")
    user_id   = optional(string, "")
    models    = optional(list(string), [])
    budget    = optional(number, null)
  }))
  default = []
}

# =============================================================================
# MCP Server Configuration
# =============================================================================

variable "litellm_mcp_servers" {
  description = <<-EOT
    MCP (Model Context Protocol) server configurations for LiteLLM.
    These servers provide additional tools and capabilities to LLMs via the MCP protocol.
    
    LiteLLM supports three MCP transports:
    - stdio   : Standard Input/Output (local command execution)
    - sse     : Server-Sent Events
    - http    : Streamable HTTP

    All servers support:
    - alias: Optional alias for the server (defaults to server name if not specified)
             Aliases are configured separately via mcp_aliases in LiteLLM's config

    For stdio servers (command-based), specify:
    - command: The executable (e.g., "node", "python")
    - args: Command arguments (list of strings)
    - env: Environment variables (map, can reference os.environ/VAR_NAME)

    For http/sse servers, specify:
    - url: The server URL
    - auth_type: Optional authentication type (bearer_token, oauth2, aws_sigv4)
    - auth_value: The auth token/value (can reference os.environ/VAR_NAME) — for bearer_token
    - client_id: OAuth2 client ID (can reference os.environ/VAR_NAME) — for oauth2
    - client_secret: OAuth2 client secret (can reference os.environ/VAR_NAME) — for oauth2
    - oauth2_flow: OAuth2 flow type (e.g., 'client_credentials') — for oauth2
    - token_url: OAuth2 token endpoint URL — for oauth2
    - authorization_url: OAuth2 authorization endpoint URL — for oauth2
    - scope: OAuth2 scope parameter (single string, deprecated - use scopes) — for oauth2
    - scopes: OAuth2 scopes array (e.g., ['org:YOUR_ORG_ID']) — for oauth2
    - static_headers: Additional static headers (e.g., {'X-Selected-Org': 'ORG_ID'}) — for http/sse
    - mcp_info: Additional MCP configuration (e.g., {'allow_all_keys': true}) — for http/sse

    NOTE: MCP server names must comply with SEP-986 (alphanumeric + underscores).
    Starting with LiteLLM v1.80.18, non-compliant names are rejected.

    Example (stdio):
    litellm_mcp_servers = {
      umappollination = {
        alias       = "umappollination"
        transport   = "stdio"
        command     = "node"
        args        = ["/usr/local/lib/node_modules/@pollinations/model-context-protocol/pollinations-mcp.js"]
        env         = { POLLINATIONS_API_KEY = "os.environ/POLLINATIONS_API_KEY" }
        description = "Pollinations AI image generation"
      }
    }

    Example (http with bearer token):
    litellm_mcp_servers = {
      tavily_search = {
        alias       = "tavily"
        transport   = "http"
        url         = "https://mcp.tavily.com/mcp"
        auth_type   = "bearer_token"
        auth_value  = "os.environ/TAVILY_API_KEY"
        description = "Tavily web search"
      }
    }

    Example (http with OAuth2):
    litellm_mcp_servers = {
      pinkfish_excel = {
        alias          = "pinkfish_excel"
        transport      = "http"
        url            = "https://mcp.app.pinkfish.ai/microsoft-excel"
        auth_type      = "oauth2"
        oauth2_flow    = "client_credentials"
        client_id      = "os.environ/PINKFISH_CLIENT_ID"
        client_secret  = "os.environ/PINKFISH_CLIENT_SECRET"
        token_url      = "https://app-api.app.pinkfish.ai/oauth/token"
        scopes         = ["os.environ/PINKFISH_SCOPE"]
        static_headers = { "X-Selected-Org" = "os.environ/PINKFISH_ORG_ID" }
        mcp_info       = { "allow_all_keys" = true }
        description    = "Pinkfish Excel MCP server"
      }
    }
  EOT
  type = map(object({
    alias             = optional(string, "")
    transport         = optional(string, "stdio")
    command           = optional(string, "")
    args              = optional(list(string), [])
    env               = optional(map(string), {})
    url               = optional(string, "")
    auth_type         = optional(string, "")
    auth_value        = optional(string, "")
    client_id         = optional(string, "")
    client_secret     = optional(string, "")
    oauth2_flow       = optional(string, "")
    token_url         = optional(string, "")
    authorization_url = optional(string, "")
    scope             = optional(string, "")
    scopes            = optional(list(string), [])
    static_headers    = optional(map(string), {})
    mcp_info          = optional(map(any), {})
    description       = optional(string, "")
  }))
  default = {}

  validation {
    condition = alltrue([
      for name, config in var.litellm_mcp_servers :
      can(regex("^[a-zA-Z][a-zA-Z0-9_]*$", name))
    ])
    error_message = "MCP server names must start with a letter and contain only alphanumeric characters and underscores (SEP-986 compliance)."
  }

  validation {
    condition = alltrue([
      for name, config in var.litellm_mcp_servers :
      config.transport == "stdio" ? config.command != "" : config.url != ""
    ])
    error_message = "stdio servers require 'command', http/sse servers require 'url'."
  }
}

variable "litellm_mcp_secrets" {
  description = <<-EOT
    Map of environment variable names to AWS Secrets Manager secret references
    for MCP server API keys and credentials. Works identically to litellm_model_secrets.

    These secrets are read at Terraform apply time and injected as env vars.
    MCP servers can then reference them via os.environ/VAR_NAME in their env config.

    SECURITY WARNING: Same as litellm_model_secrets - values will be in Terraform state.

    Example:
    litellm_mcp_secrets = {
      POLLINATIONS_API_KEY = { secret_name = "riai/dev/pollinations-api-key" }
      TAVILY_API_KEY       = { secret_name = "riai/dev/tavily", secret_key = "api_key" }
    }
  EOT
  type = map(object({
    secret_name = string
    secret_key  = optional(string, "")
  }))
  default = {}
}

# =============================================================================
# Dynatrace OpenTelemetry Configuration
# =============================================================================

variable "enable_dynatrace_otel" {
  description = "Enable OpenTelemetry export to Dynatrace for AI observability"
  type        = bool
  default     = false
}

variable "dynatrace_api_url" {
  description = "Dynatrace tenant API URL (e.g., https://<env-id>.live.dynatrace.com/api). Used to derive the OTLP endpoint."
  type        = string
  default     = ""

  validation {
    condition     = !var.enable_dynatrace_otel || var.dynatrace_api_url != ""
    error_message = "dynatrace_api_url must not be empty when enable_dynatrace_otel is true."
  }
}

variable "dynatrace_otel_token" {
  description = "Dynatrace API token with metrics.ingest, logs.ingest, and openTelemetryTrace.ingest scopes"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = !var.enable_dynatrace_otel || var.dynatrace_otel_token != ""
    error_message = "dynatrace_otel_token must not be empty when enable_dynatrace_otel is true."
  }
}
