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

# =============================================================================
# Keycloak Client Configuration
# =============================================================================

variable "keycloak_client_id" {
  description = "Keycloak client ID for Marketplace"
  type        = string
  default     = "marketplace-public-client"
}

variable "use_keycloak_ssm" {
  description = "Whether to read Keycloak configuration from SSM Parameter Store"
  type        = bool
  default     = true
}

# =============================================================================
# URL Configuration
# =============================================================================

variable "domain_name" {
  description = "Domain name for the environment (e.g., app-coe.com). If empty, will be read from SSM."
  type        = string
  default     = ""
}

variable "use_ssm_domain" {
  description = "Whether to read domain_name from SSM Parameter Store"
  type        = bool
  default     = true
}

variable "marketplace_path" {
  description = "URL path for marketplace application"
  type        = string
  default     = "/marketplace"
}

# =============================================================================
# Resource Tags
# =============================================================================

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}

variable "client_id" {
  description = "Client identifier for tagging"
  type        = string
  default     = "riai"
}

variable "product" {
  description = "Product name for tagging"
  type        = string
  default     = "responsible-ai"
}

variable "owner" {
  description = "Owner for tagging"
  type        = string
  default     = "coe-team"
}

variable "managed_by" {
  description = "Managed by for tagging"
  type        = string
  default     = "opentofu"
}
