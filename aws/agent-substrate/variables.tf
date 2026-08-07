# =============================================================================
# Variables for Agent Substrate Root
# =============================================================================

variable "aws_region" {
  description = "AWS region for deployment"
  type        = string
  default     = "us-east-1"
}

variable "environment_name" {
  description = "GitHub Environment name — injected automatically by the opentofu-plan/apply actions"
  type        = string
  default     = ""
}

variable "agent_environment" {
  description = "GitHub Environment name for the agent cluster (drives OIDC auth and cluster resolution)"
  type        = string
}

variable "canvas_environment" {
  description = "Canvas primary environment name (e.g. devops12). Drives SSM prefix for credential reads and namespace/resource naming."
  type        = string
}

variable "trust_level" {
  description = "Agent trust level: 'sandbox' or 'production'. Determines namespace name and SSM output path."
  type        = string

  validation {
    condition     = contains(["sandbox", "production"], var.trust_level)
    error_message = "trust_level must be 'sandbox' or 'production'."
  }
}

variable "enable_agent_tavily" {
  description = "Read Tavily API key from SSM and include it in agent-secrets. Set false for environments where the SSM parameter does not exist."
  type        = bool
  default     = false
}

variable "agent_parallel_api_key" {
  description = "Parallel AI API key for agent web search. Passed as a secret variable (GitHub Secret source) — not stored in SSM."
  type        = string
  sensitive   = true
  default     = ""
}

# -----------------------------------------------------------------------------
# Tagging
# -----------------------------------------------------------------------------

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
  description = "Managed-by value for resource tagging"
  type        = string
  default     = "terraform"
}
