# =============================================================================
# Variables for Products Module
# =============================================================================

# -----------------------------------------------------------------------------
# Environment Configuration
# -----------------------------------------------------------------------------

variable "environment_name" {
  description = "Name of the environment (e.g., devops01, devops03, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Type of environment (sandbox, development, production)"
  type        = string
  default     = "development"

  validation {
    condition     = contains(["sandbox", "development", "production"], var.environment_type)
    error_message = "environment_type must be one of: sandbox, development, production"
  }
}

variable "aws_region" {
  description = "AWS region for deployment"
  type        = string
  default     = "us-east-1"
}

# -----------------------------------------------------------------------------
# Feature Flags - Enable/Disable Products
# -----------------------------------------------------------------------------

variable "enable_marketplace" {
  description = "Enable Marketplace product deployment"
  type        = bool
  default     = false
}

# Future products - uncomment as needed
# variable "enable_analytics" {
#   description = "Enable Analytics product deployment"
#   type        = bool
#   default     = false
# }

# variable "enable_reporting" {
#   description = "Enable Reporting product deployment"
#   type        = bool
#   default     = false
# }

# -----------------------------------------------------------------------------
# URL Configuration
# -----------------------------------------------------------------------------

variable "domain_name" {
  description = "Base domain name for URL construction (e.g., riai.rockwellautomation.com)"
  type        = string
  default     = ""
}

variable "enable_https" {
  description = "Whether to use HTTPS for URLs"
  type        = bool
  default     = true
}

variable "use_ssm_domain" {
  description = "Whether to read domain_name from SSM if not provided"
  type        = bool
  default     = true
}

# -----------------------------------------------------------------------------
# Keycloak Configuration
# -----------------------------------------------------------------------------

variable "keycloak_admin_password" {
  description = "Keycloak admin password for provider authentication. Passed from pipeline environment secrets."
  type        = string
  sensitive   = true
}

# -----------------------------------------------------------------------------
# Marketplace Configuration
# -----------------------------------------------------------------------------

variable "marketplace_path" {
  description = "URL path for Marketplace (e.g., /marketplace)"
  type        = string
  default     = "/marketplace"
}

variable "marketplace_keycloak_client_id" {
  description = "Keycloak client ID for Marketplace"
  type        = string
  default     = "marketplace-public-client"
}

# -----------------------------------------------------------------------------
# Tagging
# -----------------------------------------------------------------------------

variable "client_id" {
  description = "Client identifier for resource naming"
  type        = string
  default     = "riai"
}

variable "product" {
  description = "Product name for tagging"
  type        = string
  default     = "RIAI"
}

variable "owner" {
  description = "Owner of the resources"
  type        = string
  default     = "Platform Team"
}

variable "managed_by" {
  description = "Tool or team managing these resources"
  type        = string
  default     = "OpenTofu"
}

variable "tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}
