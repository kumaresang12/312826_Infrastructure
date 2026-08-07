# =============================================================================
# Variables for Canvas Agent Substrate Sub-module
# =============================================================================

variable "environment_name" {
  description = "Name of the environment (e.g., devops01, devops18, prod01)"
  type        = string
}

variable "trust_level" {
  description = "Agent tier to provision: 'sandbox' or 'production'. Determines namespace name and SSM output path."
  type        = string

  validation {
    condition     = contains(["sandbox", "production"], var.trust_level)
    error_message = "trust_level must be 'sandbox' or 'production'."
  }
}

variable "agent_cluster_name" {
  description = "EKS cluster name to provision the agent substrate on."
  type        = string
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

variable "ssm_prefix" {
  description = "SSM path prefix for this environment, e.g. /devops19/riai"
  type        = string
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}
