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

variable "enable_canvas" {
  description = "Enable Canvas product deployment"
  type        = bool
  default     = false
}

variable "enable_control_tower" {
  description = "Enable Control Tower product deployment"
  type        = bool
  default     = false
}

variable "enable_enterprise_memory" {
  description = "Enable Enterprise Memory product deployment"
  type        = bool
  default     = false
}

variable "enable_integration_hub" {
  description = "Enable Integration Hub product deployment"
  type        = bool
  default     = false
}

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
# Canvas Configuration
# -----------------------------------------------------------------------------

variable "canvas_path" {
  description = "URL path for Canvas (e.g., /canvas)"
  type        = string
  default     = "/canvas"
}

variable "canvas_keycloak_client_id" {
  description = "Keycloak client ID for Canvas"
  type        = string
  default     = "canvas-public-client"
}

# -----------------------------------------------------------------------------
# Control Tower Configuration
# -----------------------------------------------------------------------------

variable "control_tower_path" {
  description = "URL path for Control Tower (e.g., /control-tower)"
  type        = string
  default     = "/control-tower"
}

variable "control_tower_keycloak_client_id" {
  description = "Keycloak client ID for Control Tower"
  type        = string
  default     = "control-tower-public-client"
}

# -----------------------------------------------------------------------------
# Enterprise Memory Configuration
# -----------------------------------------------------------------------------

variable "enterprise_memory_path" {
  description = "URL path for Enterprise Memory (e.g., /enterprise-memory)"
  type        = string
  default     = "/enterprise-memory"
}

variable "enterprise_memory_keycloak_client_id" {
  description = "Keycloak client ID for Enterprise Memory"
  type        = string
  default     = "enterprise-memory-public-client"
}

# -----------------------------------------------------------------------------
# Integration Hub Configuration
# -----------------------------------------------------------------------------

variable "integration_hub_path" {
  description = "URL path for Integration Hub (e.g., /integration-hub)"
  type        = string
  default     = "/integration-hub"
}

variable "integration_hub_keycloak_client_id" {
  description = "Keycloak client ID for Integration Hub"
  type        = string
  default     = "integration-hub-public-client"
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
