# =============================================================================
# Variables for Connectors Component Module
# =============================================================================

variable "keycloak_realm_name" {
  description = "Keycloak realm name"
  type        = string
}

variable "keycloak_name_prefix" {
  description = "Prefix used for Connectors Keycloak role/group naming"
  type        = string
  default     = "312826-RIAI"
}

variable "keycloak_name_env_code" {
  description = "Environment code segment used in Connectors Keycloak role/group names"
  type        = string
  default     = "N"
}

variable "oidc_identity_provider_alias" {
  description = "Alias of external OIDC identity provider configured in Keycloak"
  type        = string
  default     = "accenture-oidc"
}

variable "oidc_identity_provider_mapper_sync_mode" {
  description = "Sync mode applied by Connectors identity provider mappers"
  type        = string
  default     = "FORCE"
}
