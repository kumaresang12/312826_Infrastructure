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
  description = "Environment type (sandbox, development, test, performance, production)"
  type        = string
  default     = "sandbox"
}

# =============================================================================
# Tagging Configuration
# =============================================================================

variable "client_id" {
  description = "Client identifier (e.g., devops03, pesb01)"
  type        = string
}

variable "product" {
  description = "Product name for resource tagging"
  type        = string
  default     = "secgov"
}

variable "owner" {
  description = "Owner team for resource tagging"
  type        = string
  default     = "SRE"
}

variable "managed_by" {
  description = "Team managing this infrastructure"
  type        = string
  default     = "SRE IAC DevOps"
}

variable "tags" {
  description = "Additional tags to apply to resources (merged with common_tags)"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Feature Flags
# =============================================================================

variable "enable_s3" {
  description = "Enable S3 bucket + IRSA sub-module"
  type        = bool
  default     = true
}

variable "enable_tenant_setup" {
  description = "Enable creation of the tenant_a Keycloak realm, 4 OIDC clients, 6 test users, client roles, and OBO scope mappings on the existing Keycloak instance in the cluster. Requires the Keycloak pipeline to have been applied first so the external URL is in SSM. Set true for sandbox (devops17) and development (dev01)."
  type        = bool
  default     = false
}

# =============================================================================
# Keycloak Tenant Configuration (used when enable_tenant_setup = true)
# =============================================================================

variable "keycloak_admin_user" {
  description = "Keycloak admin username (used to configure the keycloak provider and OBO scope-mapping calls)"
  type        = string
  default     = "admin"
}

variable "keycloak_admin_password" {
  description = "Keycloak admin password. Pass via TF_VAR_keycloak_admin_password or the workflow secret. Required when enable_tenant_setup = true."
  type        = string
  sensitive   = true
  default     = ""

  validation {
    condition     = !var.enable_tenant_setup || trimspace(var.keycloak_admin_password) != ""
    error_message = "keycloak_admin_password must be set to a non-empty value when enable_tenant_setup is true."
  }
}

variable "tenant_realm_name" {
  description = "Name of the Keycloak realm to create for tenant testing"
  type        = string
  default     = "tenant_a"
}

variable "tenant_region" {
  description = "AWS region value injected as a hardcoded 'region' claim in web client tokens"
  type        = string
  default     = ""
}

variable "tenant_users_password" {
  description = "Password assigned to all six test users. Pass via TF_VAR_tenant_users_password or the workflow secret."
  type        = string
  sensitive   = true
  default     = ""

  validation {
    condition     = !var.enable_tenant_setup || trimspace(var.tenant_users_password) != ""
    error_message = "tenant_users_password must be set to a non-empty value when enable_tenant_setup is true."
  }
}

variable "tenant_marketplace_backend_core_client_id" {
  description = "Client ID for the Marketplace Backend Core OIDC client"
  type        = string
  default     = "marketplace-backend-core"
}

variable "tenant_marketplace_web_core_client_id" {
  description = "Client ID for the Marketplace Web Core OIDC client"
  type        = string
  default     = "marketplace-web-core"
}

variable "tenant_canvas_backend_core_client_id" {
  description = "Client ID for the Canvas Backend Core OIDC client"
  type        = string
  default     = "canvas-backend-core"
}

variable "tenant_canvas_web_core_client_id" {
  description = "Client ID for the Canvas Web Core OIDC client"
  type        = string
  default     = "canvas-web-core"
}

# =============================================================================
# SecGov / Evidence API Configuration
# =============================================================================

variable "secgov_namespace" {
  description = "Kubernetes namespace for the Evidence API"
  type        = string
  default     = "security-api"
}

variable "secgov_service_account_name" {
  description = "Kubernetes ServiceAccount name for Evidence API"
  type        = string
  default     = "evidence-api-sa"
}

variable "create_namespace" {
  description = "Whether to create the Kubernetes namespace for SecGov. Set to false if it already exists."
  type        = bool
  default     = true
}
