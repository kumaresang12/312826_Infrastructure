# =============================================================================
# Variables for UMP Submodule
# =============================================================================

variable "environment_name" {
  description = "Name of the environment (e.g., devops01, devops18, prod01)"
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

variable "keycloak_name_prefix" {
  description = "Prefix used for UMP Keycloak role/group naming"
  type        = string
  default     = "312826-RIAI"
}

variable "keycloak_name_env_code" {
  description = "Environment code segment used in UMP Keycloak role/group names"
  type        = string
  default     = "N"
}

variable "oidc_identity_provider_alias" {
  description = "Alias of external OIDC identity provider configured in Keycloak"
  type        = string
  default     = "accenture-oidc"
}

variable "oidc_identity_provider_mapper_sync_mode" {
  description = "Sync mode applied by UMP identity provider mappers"
  type        = string
  default     = "FORCE"
}

variable "enable_oidc_role_mappers" {
  description = "Whether to create UMP identity provider mappers"
  type        = bool
  default     = true
}

variable "keycloak_default_group_mode" {
  description = "Controls creation of new generic groups. 'restricted' creates them; 'permissive' skips them."
  type        = string
  default     = "restricted"
}

variable "enable_granular_env_access" {
  description = "Whether to create the authorized_idp data source lookup and new generic groups."
  type        = bool
  default     = false
}

variable "enable_canvas_integration" {
  description = "Whether to integrate Canvas client roles into UMP groups (only set to true if Canvas is deployed in this environment)"
  type        = bool
  default     = false
}

variable "canvas_web_manager_role_id" {
  description = "Keycloak role ID for canvas-web-core manager (sourced from Canvas module output)"
  type        = string
  default     = null
}

variable "canvas_web_viewer_role_id" {
  description = "Keycloak role ID for canvas-web-core viewer (sourced from Canvas module output)"
  type        = string
  default     = null
}

variable "canvas_backend_manager_role_id" {
  description = "Keycloak role ID for canvas-backend-core manager (sourced from Canvas module output)"
  type        = string
  default     = null
}

variable "canvas_backend_viewer_role_id" {
  description = "Keycloak role ID for canvas-backend-core viewer (sourced from Canvas module output)"
  type        = string
  default     = null
}

variable "keycloak_client_id" {
  description = "Keycloak client ID for UMP"
  type        = string
  default     = "ump-web-core"
}

variable "keycloak_client_id_backend" {
  description = "Keycloak client ID for UMP Backend"
  type        = string
  default     = "ump-backend-core"
}

# -----------------------------------------------------------------------------
# URL Configuration
# -----------------------------------------------------------------------------

variable "domain_name" {
  description = "Base domain name"
  type        = string
  default     = ""
}

variable "ump_path" {
  description = "URL path for UMP"
  type        = string
  default     = "/riai/ump"
}

variable "environment_base_url" {
  description = "Base URL for the environment (e.g., https://devops18.riai.rockwellautomation.com)"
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