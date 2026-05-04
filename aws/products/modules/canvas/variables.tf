# =============================================================================
# Variables for Canvas Submodule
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

variable "keycloak_name_prefix" {
  description = "Prefix used for Canvas Keycloak role/group naming"
  type        = string
  default     = "312826-RIAI"
}

variable "keycloak_name_env_code" {
  description = "Environment code segment used in Canvas Keycloak role/group names"
  # Default "N" represents the neutral/non-production environment code when no specific code is provided.
  type        = string
  default     = "N"
}

variable "oidc_identity_provider_alias" {
  description = "Alias of external OIDC identity provider configured in Keycloak"
  type        = string
  default     = "accenture-oidc"
}

variable "oidc_identity_provider_mapper_sync_mode" {
  description = "Sync mode applied by Canvas identity provider mappers"
  type        = string
  default     = "FORCE"
}

variable "enable_oidc_role_mappers" {
  description = "Whether to create Canvas identity provider mappers"
  type        = bool
  default     = true
}

variable "pkce_code_challenge_method" {
  description = "PKCE code challenge method for canvas-web client (empty or S256)"
  type        = string
  default     = ""
}

variable "keycloak_client_id" {
  description = "Keycloak client ID for Canvas"
  type        = string
  default     = "canvas-web-core"
}

variable "keycloak_client_id_backend" {
  description = "Keycloak client ID for Canvas Backend"
  type        = string
  default     = "canvas-backend-core"
}

variable "marketplace_client_id" {
  description = "Keycloak client ID for Marketplace (passed from parent module)"
  type        = string
  default     = ""
}

variable "marketplace_backend_admin_role" {
  description = "Name of the Marketplace Backend admin role created in Keycloak (passed from parent module)"
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# URL Configuration
# -----------------------------------------------------------------------------

variable "domain_name" {
  description = "Base domain name"
  type        = string
  default     = ""
}

variable "canvas_path" {
  description = "URL path for Canvas"
  type        = string
  default     = "/riai/canvas"
}

variable "environment_base_url" {
  description = "Base URL for the environment (e.g., https://devops03.riai.rockwellautomation.com)"
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# IRSA Configuration
# -----------------------------------------------------------------------------

variable "enable_irsa" {
  description = "Enable IRSA (IAM Roles for Service Accounts) for the Canvas backend. Requires EKS OIDC provider SSM parameters to be populated by the Foundation pipeline."
  type        = bool
  default     = false
}

variable "canvas_namespace" {
  description = "Kubernetes namespace where the Canvas backend runs (used to scope the IRSA trust policy)"
  type        = string
  default     = "canvas"
}

variable "canvas_service_account_name" {
  description = "Kubernetes service account name for the Canvas backend (used in the IRSA trust policy). The service account itself is created by the application pipeline."
  type        = string
  default     = "canvas-backend"
}

# -----------------------------------------------------------------------------
# Tagging
# -----------------------------------------------------------------------------

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}
