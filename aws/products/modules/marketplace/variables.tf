# =============================================================================
# Variables for Marketplace Submodule
# =============================================================================

variable "environment_name" {
  description = "Name of the environment (e.g., devops01, devops03, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Type of environment (sandbox, development, production)"
  type        = string
}

variable "aws_region" {
  description = "AWS region for deployment"
  type        = string
}

# -----------------------------------------------------------------------------
# Keycloak Configuration (passed from parent module)
# -----------------------------------------------------------------------------

variable "keycloak_realm_name" {
  description = "Keycloak realm name"
  type        = string
}

variable "keycloak_external_url" {
  description = "Keycloak external URL"
  type        = string
}

variable "keycloak_client_id" {
  description = "Keycloak client ID for Marketplace"
  type        = string
  default     = "marketplace-web-core"
}

variable "keycloak_client_id_backend" {
  description = "Keycloak client ID for Marketplace Backend"
  type        = string
  default     = "marketplace-backend-core"
}

# -----------------------------------------------------------------------------
# URL Configuration
# -----------------------------------------------------------------------------

variable "domain_name" {
  description = "Base domain name"
  type        = string
  default     = ""
}

variable "marketplace_path" {
  description = "URL path for Marketplace"
  type        = string
  default     = "/riai/marketplace"
}

variable "environment_base_url" {
  description = "Base URL for the environment (e.g., https://devops03.riai.rockwellautomation.com)"
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# Tagging
# -----------------------------------------------------------------------------

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}
