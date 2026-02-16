# =============================================================================
# Keycloak Realm Automation Configuration
# =============================================================================
# This file manages the automated configuration of Keycloak realms.
# The actual realm creation is done via the Admin REST API using the
# configure-keycloak.sh script. These resources handle:
# - Variables for realm configuration
# - SSM parameters for storing admin credentials
# - Local values for derived URLs
#
# Note: Client creation (e.g., for Temporal) is handled by downstream services
# using the keycloak/keycloak OpenTofu provider. This allows each service to
# manage its own Keycloak client independently.
# =============================================================================

# =============================================================================
# Variables for Realm Configuration
# =============================================================================

variable "keycloak_realm_name" {
  description = "Name of the Keycloak realm to create"
  type        = string
  default     = "riai-sec"
}

variable "keycloak_realm_display_name" {
  description = "Display name for the Keycloak realm"
  type        = string
  default     = "RIAI Security"
}

variable "enable_realm_automation" {
  description = "Enable automated realm configuration via Admin API"
  type        = bool
  default     = true
}

# =============================================================================
# Local Values for Realm URLs
# =============================================================================

locals {
  # Keycloak realm configuration
  keycloak_realm_name         = var.keycloak_realm_name
  keycloak_realm_display_name = var.keycloak_realm_display_name

  # OIDC endpoint URLs for the realm
  keycloak_issuer_url = local.resolved_domain_name != "" ? "${local.keycloak_external_url}/realms/${local.keycloak_realm_name}" : ""
  keycloak_auth_url   = local.keycloak_issuer_url != "" ? "${local.keycloak_issuer_url}/protocol/openid-connect/auth" : ""
  keycloak_token_url  = local.keycloak_issuer_url != "" ? "${local.keycloak_issuer_url}/protocol/openid-connect/token" : ""
  keycloak_jwks_url   = local.keycloak_issuer_url != "" ? "${local.keycloak_issuer_url}/protocol/openid-connect/certs" : ""
  keycloak_logout_url = local.keycloak_issuer_url != "" ? "${local.keycloak_issuer_url}/protocol/openid-connect/logout" : ""
}

# =============================================================================
# SSM Parameters for Realm Configuration
# =============================================================================
# These SSM parameters store the realm configuration for downstream services.
# =============================================================================

# Realm name
resource "aws_ssm_parameter" "keycloak_realm_name" {
  name        = "${local.ssm_prefix}/keycloak/realm_name"
  type        = "String"
  value       = local.keycloak_realm_name
  description = "Keycloak realm name for OIDC authentication"

  tags = local.common_tags
}

# Realm display name
resource "aws_ssm_parameter" "keycloak_realm_display_name" {
  name        = "${local.ssm_prefix}/keycloak/realm_display_name"
  type        = "String"
  value       = local.keycloak_realm_display_name
  description = "Keycloak realm display name"

  tags = local.common_tags
}

# =============================================================================
# Keycloak Admin Credentials SSM Parameters
# =============================================================================
# These parameters store admin credentials for downstream services to use
# with the keycloak/keycloak OpenTofu provider to create their own clients.
# =============================================================================

resource "aws_ssm_parameter" "keycloak_admin_password" {
  name        = "${local.ssm_prefix}/keycloak/admin_password"
  type        = "SecureString"
  value       = var.keycloak_admin_password
  description = "Keycloak admin password for provider authentication"

  tags = local.common_tags
}

# =============================================================================
# OIDC Endpoint SSM Parameters (for downstream services)
# =============================================================================

resource "aws_ssm_parameter" "keycloak_issuer_url" {
  count = local.keycloak_issuer_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/oidc/issuer_url"
  type        = "String"
  value       = local.keycloak_issuer_url
  description = "Keycloak OIDC issuer URL"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_auth_url" {
  count = local.keycloak_auth_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/oidc/auth_url"
  type        = "String"
  value       = local.keycloak_auth_url
  description = "Keycloak OIDC authorization endpoint"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_token_url" {
  count = local.keycloak_token_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/oidc/token_url"
  type        = "String"
  value       = local.keycloak_token_url
  description = "Keycloak OIDC token endpoint"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_jwks_url" {
  count = local.keycloak_jwks_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/oidc/jwks_url"
  type        = "String"
  value       = local.keycloak_jwks_url
  description = "Keycloak OIDC JWKS endpoint for token verification"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_logout_url" {
  count = local.keycloak_logout_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/oidc/logout_url"
  type        = "String"
  value       = local.keycloak_logout_url
  description = "Keycloak OIDC logout endpoint"

  tags = local.common_tags
}

# =============================================================================
# Outputs for Realm Configuration
# =============================================================================

output "keycloak_realm_name" {
  description = "Name of the Keycloak realm"
  value       = local.keycloak_realm_name
}

output "keycloak_realm_display_name" {
  description = "Display name of the Keycloak realm"
  value       = local.keycloak_realm_display_name
}

output "keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL"
  value       = local.keycloak_issuer_url
  sensitive   = true
}

output "keycloak_auth_url" {
  description = "Keycloak OIDC authorization URL"
  value       = local.keycloak_auth_url
  sensitive   = true
}

output "keycloak_token_url" {
  description = "Keycloak OIDC token URL"
  value       = local.keycloak_token_url
  sensitive   = true
}

output "keycloak_jwks_url" {
  description = "Keycloak OIDC JWKS URL"
  value       = local.keycloak_jwks_url
  sensitive   = true
}
