# =============================================================================
# Variables for Integration Hub Submodule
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
  description = "Prefix used for Integration Hub Keycloak role/group naming"
  type        = string
  default     = "312826-RIAI"
}

variable "keycloak_name_env_code" {
  description = "Environment code segment used in Integration Hub Keycloak role/group names"
  type        = string
  default     = "N"
}

variable "oidc_identity_provider_alias" {
  description = "Alias of external OIDC identity provider configured in Keycloak"
  type        = string
  default     = "accenture-oidc"
}

variable "oidc_identity_provider_mapper_sync_mode" {
  description = "Sync mode applied by Integration Hub identity provider mappers"
  type        = string
  default     = "FORCE"
}

variable "enable_oidc_role_mappers" {
  description = "Whether to create Integration Hub identity provider mappers"
  type        = bool
  default     = true
}

variable "keycloak_client_id" {
  description = "Keycloak client ID for Integration Hub"
  type        = string
  default     = "integration-hub-web-core"
}

variable "keycloak_client_id_backend" {
  description = "Keycloak client ID for Integration Hub Backend"
  type        = string
  default     = "integration-hub-backend-core"
}

# -----------------------------------------------------------------------------
# URL Configuration
# -----------------------------------------------------------------------------

variable "domain_name" {
  description = "Base domain name"
  type        = string
  default     = ""
}

variable "integration_hub_path" {
  description = "URL path for Integration Hub"
  type        = string
  default     = "/riai/integration_hub"
}

variable "environment_base_url" {
  description = "Base URL for the environment (e.g., https://devops03.riai.rockwellautomation.com)"
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# IRSA Configuration
# -----------------------------------------------------------------------------

variable "integration_hub_namespace" {
  description = "Kubernetes namespace where Integration Hub is deployed"
  type        = string
  default     = "integration-hub-v3"
}

variable "integration_hub_service_account_name" {
  description = "Kubernetes service account name for Integration Hub"
  type        = string
  default     = "integration-hub"
}

# -----------------------------------------------------------------------------
# Tagging
# -----------------------------------------------------------------------------

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}