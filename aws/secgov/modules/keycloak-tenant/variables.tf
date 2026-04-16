# =============================================================================
# Keycloak Tenant Sub-Module Variables
# =============================================================================

# =============================================================================
# Realm
# =============================================================================

variable "realm_name" {
  description = "Name of the Keycloak realm to create (e.g., tenant_a)"
  type        = string
  default     = "tenant_a"
}

variable "region" {
  description = "AWS region value injected as a hardcoded 'region' claim in web client tokens"
  type        = string
}

# =============================================================================
# Client IDs
# =============================================================================

variable "marketplace_backend_core_client_id" {
  description = "Client ID for the Marketplace Backend Core OIDC client"
  type        = string
  default     = "marketplace-backend-core"
}

variable "marketplace_web_core_client_id" {
  description = "Client ID for the Marketplace Web Core OIDC client"
  type        = string
  default     = "marketplace-web-core"
}

variable "canvas_backend_core_client_id" {
  description = "Client ID for the Canvas Backend Core OIDC client"
  type        = string
  default     = "canvas-backend-core"
}

variable "canvas_web_core_client_id" {
  description = "Client ID for the Canvas Web Core OIDC client"
  type        = string
  default     = "canvas-web-core"
}

# =============================================================================
# Test User Usernames
# =============================================================================

variable "admin_username" {
  description = "Username for the admin test user"
  type        = string
  default     = "test-admin"
}

variable "user_username" {
  description = "Username for the user test user"
  type        = string
  default     = "test-user"
}

variable "manager_username" {
  description = "Username for the manager test user"
  type        = string
  default     = "test-manager"
}

variable "viewer_username" {
  description = "Username for the viewer test user"
  type        = string
  default     = "test-viewer"
}

variable "invalid_username" {
  description = "Username for the invalid test user (has a role with no OPA policy coverage — denial test)"
  type        = string
  default     = "test-invalid"
}

variable "contributor_username" {
  description = "Username for the contributor test user"
  type        = string
  default     = "test-contributor"
}

variable "users_password" {
  description = "Password assigned to all six test users. Pass via TF_VAR_users_password or -var."
  type        = string
  sensitive   = true
}

# =============================================================================
# Keycloak Admin (used by local-exec for OBO scope-mapping calls)
# =============================================================================

variable "keycloak_url" {
  description = "Keycloak external base URL (e.g., https://env.example.com/keycloak)"
  type        = string
}

variable "keycloak_admin_user" {
  description = "Keycloak admin username"
  type        = string
  default     = "admin"
}

variable "keycloak_admin_password" {
  description = "Keycloak admin password. Passed as an environment variable to local-exec to avoid shell exposure."
  type        = string
  sensitive   = true
}
