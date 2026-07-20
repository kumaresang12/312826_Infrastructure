# =============================================================================
# Variables for Control Plane Submodule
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
  description = "Prefix used for Control Plane Keycloak role/group naming"
  type        = string
  default     = "312826-RIAI"
}

variable "keycloak_name_env_code" {
  description = "Environment code segment used in Control Plane Keycloak role/group names"
  # Default "N" represents the neutral/non-production environment code when no specific code is provided.
  type    = string
  default = "N"
}

variable "oidc_identity_provider_alias" {
  description = "Alias of external OIDC identity provider configured in Keycloak"
  type        = string
  default     = "accenture-oidc"
}

variable "oidc_identity_provider_mapper_sync_mode" {
  description = "Sync mode applied by Control Plane identity provider mappers"
  type        = string
  default     = "FORCE"
}

variable "enable_oidc_role_mappers" {
  description = "Whether to create Control Plane identity provider mappers"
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

variable "keycloak_client_id" {
  description = "Keycloak client ID for Control Plane web (public client)"
  type        = string
  default     = "control-plane-web-core"
}

variable "keycloak_client_id_backend" {
  description = "Keycloak client ID for Control Plane Backend (confidential client)"
  type        = string
  default     = "control-plane-backend-core"
}

variable "pkce_code_challenge_method" {
  description = "PKCE code challenge method for control-plane-web client (empty or S256)"
  type        = string
  default     = "S256"
}

# -----------------------------------------------------------------------------
# URL Configuration
# -----------------------------------------------------------------------------

variable "domain_name" {
  description = "Base domain name"
  type        = string
  default     = ""
}

variable "control_plane_path" {
  description = "URL path for Control Plane web (e.g., /riai/cp-superadmin-web)"
  type        = string
  default     = "/riai/cp-superadmin-web"
}

variable "control_plane_backend_path" {
  description = "URL path for Control Plane backend (e.g., /riai/cp-superadmin-backend)"
  type        = string
  default     = "/riai/cp-superadmin-backend"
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
