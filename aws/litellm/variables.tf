# =============================================================================
# AWS Configuration
# =============================================================================

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment_name" {
  description = "Environment name used for SSM parameter paths (e.g., devops03, prod01)"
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

# =============================================================================
# LiteLLM Model Configuration
# =============================================================================

variable "litellm_model_list" {
  description = "List of LLM models to configure. litellm_params supports provider-specific fields (e.g., aws_region for Bedrock, api_version for Azure)."
  type = list(object({
    model_name     = string
    litellm_params = map(any)
  }))
  default = []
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
  default     = "/health"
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
    models    = optional(list(string), [])
    budget    = optional(number, null)
  }))
  default = []
}

# =============================================================================
# KEDA Autoscaling (replaces HPA when enabled)
# =============================================================================

variable "keda_enabled" {
  description = "Enable KEDA autoscaling for LiteLLM (mutually exclusive with HPA)"
  type        = bool
  default     = false
}

variable "keda_min_replicas" {
  description = "Minimum number of replicas when KEDA is enabled"
  type        = number
  default     = 2
}

variable "keda_max_replicas" {
  description = "Maximum number of replicas when KEDA is enabled"
  type        = number
  default     = 8
}

variable "keda_cpu_threshold" {
  description = "CPU utilization percentage to trigger scaling"
  type        = number
  default     = 80
}

variable "keda_memory_threshold" {
  description = "Memory utilization percentage to trigger scaling"
  type        = number
  default     = 80
}

variable "keda_cooldown_period" {
  description = "Seconds to wait after last trigger before scaling down"
  type        = number
  default     = 120
}

variable "keda_polling_interval" {
  description = "Seconds between each trigger check"
  type        = number
  default     = 30
}
