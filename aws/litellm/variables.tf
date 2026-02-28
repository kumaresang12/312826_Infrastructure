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

variable "litellm_release_name" {
  description = "Helm release name for LiteLLM"
  type        = string
  default     = "litellm"
}

variable "litellm_image_tag" {
  description = "LiteLLM Docker image tag"
  type        = string
  default     = "main-latest"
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

variable "store_credentials_in_ssm" {
  description = "Store LiteLLM credentials in SSM Parameter Store"
  type        = bool
  default     = true
}

# =============================================================================
# LiteLLM Database Configuration
# =============================================================================

variable "litellm_use_database" {
  description = "Use PostgreSQL database for persistent storage (API keys, usage tracking)"
  type        = bool
  default     = false
}

variable "litellm_database_url" {
  description = "PostgreSQL connection URL (if empty and use_database=true, read from SSM)"
  type        = string
  default     = ""
  sensitive   = true
}

# =============================================================================
# LiteLLM Model Configuration
# =============================================================================

variable "litellm_model_list" {
  description = "List of LLM models to configure"
  type = list(object({
    model_name    = string
    litellm_params = object({
      model    = string
      api_base = optional(string)
      api_key  = optional(string)
    })
  }))
  default = []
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
      memory = "256Mi"
      cpu    = "100m"
    }
    limits = {
      memory = "512Mi"
      cpu    = "500m"
    }
  }
}

# =============================================================================
# LiteLLM Service Configuration
# =============================================================================

variable "litellm_service_type" {
  description = "Kubernetes service type for LiteLLM"
  type        = string
  default     = "ClusterIP"
}

variable "litellm_service_port" {
  description = "LiteLLM service port"
  type        = number
  default     = 4000
}

variable "litellm_enable_ingress" {
  description = "Enable ingress for external access"
  type        = bool
  default     = false
}

variable "litellm_ingress_class" {
  description = "Ingress class name"
  type        = string
  default     = "alb"
}

variable "litellm_ingress_annotations" {
  description = "Additional ingress annotations"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Tagging
# =============================================================================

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
