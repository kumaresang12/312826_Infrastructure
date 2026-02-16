# =============================================================================
# Keycloak Realm Setup
# =============================================================================
# This file manages the complete Keycloak realm configuration:
# - Variables for realm configuration
# - Realm creation using the keycloak/keycloak OpenTofu provider
# - Realm roles and groups for RBAC
# - SSM parameters for downstream services
#
# Note: OIDC clients (e.g., for Temporal) are created by downstream services
# using the keycloak/keycloak OpenTofu provider with credentials stored in SSM.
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
# Keycloak Realm
# =============================================================================

resource "keycloak_realm" "riai" {
  realm        = var.keycloak_realm_name
  enabled      = true
  display_name = var.keycloak_realm_display_name

  # SSL/TLS Settings
  ssl_required = "external"

  # Registration Settings
  registration_allowed           = false
  registration_email_as_username = false
  remember_me                    = true
  verify_email                   = false
  login_with_email_allowed       = true
  duplicate_emails_allowed       = false
  reset_password_allowed         = true
  edit_username_allowed          = false

  # Brute Force Protection
  brute_force_protected            = true
  permanent_lockout                = false
  max_failure_wait_seconds         = 900
  minimum_quick_login_wait_seconds = 60
  wait_increment_seconds           = 60
  quick_login_check_milli_seconds  = 1000
  max_delta_time_seconds           = 43200
  failure_factor                   = 5

  # Password Policy
  password_policy = "length(12) and upperCase(1) and lowerCase(1) and digits(1) and specialChars(1) and notUsername"

  # Token Lifespans
  access_token_lifespan                    = "300"
  access_token_lifespan_for_implicit_flow  = "900"
  sso_session_idle_timeout                 = "1800"
  sso_session_max_lifespan                 = "36000"
  offline_session_idle_timeout             = "2592000"
  offline_session_max_lifespan_enabled     = false
  access_code_lifespan                     = "60"
  access_code_lifespan_user_action         = "300"
  access_code_lifespan_login               = "1800"
  action_token_generated_by_admin_lifespan = "43200"
  action_token_generated_by_user_lifespan  = "300"

  # Internationalization
  internationalization_enabled = true
  supported_locales            = ["en"]
  default_locale               = "en"

  # Security Headers
  security_defenses {
    headers {
      x_frame_options                     = "SAMEORIGIN"
      content_security_policy             = "frame-src 'self'; frame-ancestors 'self'; object-src 'none';"
      content_security_policy_report_only = ""
      x_content_type_options              = "nosniff"
      x_robots_tag                        = "none"
      x_xss_protection                    = "1; mode=block"
      strict_transport_security           = "max-age=31536000; includeSubDomains"
      referrer_policy                     = "no-referrer"
    }
    brute_force_detection {
      permanent_lockout                = false
      max_login_failures               = 5
      wait_increment_seconds           = 60
      quick_login_check_milli_seconds  = 1000
      minimum_quick_login_wait_seconds = 60
      max_failure_wait_seconds         = 900
      failure_reset_time_seconds       = 43200
    }
  }

  # SMTP Configuration (optional)
  dynamic "smtp_server" {
    for_each = var.smtp_host != "" ? [1] : []
    content {
      host              = var.smtp_host
      port              = var.smtp_port
      from              = var.smtp_from
      from_display_name = "RIAI Platform"
      starttls          = true
      ssl               = false

      dynamic "auth" {
        for_each = var.smtp_user != "" ? [1] : []
        content {
          username = var.smtp_user
          password = var.smtp_password
        }
      }
    }
  }

  # OTP Policy
  otp_policy {
    type              = "totp"
    algorithm         = "HmacSHA256"
    digits            = 6
    period            = 30
    look_ahead_window = 1
  }

  # Default Client Scopes
  default_default_client_scopes = [
    "profile",
    "email",
    "roles",
    "web-origins",
    "acr"
  ]

  default_optional_client_scopes = [
    "offline_access",
    "address",
    "phone",
    "microprofile-jwt"
  ]

  depends_on = [
    kubectl_manifest.keycloak_deployment
  ]
}

# =============================================================================
# Realm Roles
# =============================================================================

resource "keycloak_role" "admin" {
  realm_id    = keycloak_realm.riai.id
  name        = "admin"
  description = "Administrator role with full access"
}

resource "keycloak_role" "developer" {
  realm_id    = keycloak_realm.riai.id
  name        = "developer"
  description = "Developer role with read/write access to development resources"
}

resource "keycloak_role" "viewer" {
  realm_id    = keycloak_realm.riai.id
  name        = "viewer"
  description = "Read-only access to resources"
}

resource "keycloak_role" "temporal_admin" {
  realm_id    = keycloak_realm.riai.id
  name        = "temporal-admin"
  description = "Administrator access to Temporal workflows and namespaces"
}

resource "keycloak_role" "temporal_developer" {
  realm_id    = keycloak_realm.riai.id
  name        = "temporal-developer"
  description = "Developer access to Temporal workflows"
}

resource "keycloak_role" "temporal_read" {
  realm_id    = keycloak_realm.riai.id
  name        = "temporal-read"
  description = "Read-only access to Temporal workflows"
}

# =============================================================================
# Groups with Role Assignments
# =============================================================================

resource "keycloak_group" "platform_admins" {
  realm_id = keycloak_realm.riai.id
  name     = "platform-admins"
}

resource "keycloak_group_roles" "platform_admins_roles" {
  realm_id = keycloak_realm.riai.id
  group_id = keycloak_group.platform_admins.id
  role_ids = [
    keycloak_role.admin.id,
    keycloak_role.temporal_admin.id
  ]
}

resource "keycloak_group" "developers" {
  realm_id = keycloak_realm.riai.id
  name     = "developers"
}

resource "keycloak_group_roles" "developers_roles" {
  realm_id = keycloak_realm.riai.id
  group_id = keycloak_group.developers.id
  role_ids = [
    keycloak_role.developer.id,
    keycloak_role.temporal_developer.id
  ]
}

resource "keycloak_group" "viewers" {
  realm_id = keycloak_realm.riai.id
  name     = "viewers"
}

resource "keycloak_group_roles" "viewers_roles" {
  realm_id = keycloak_realm.riai.id
  group_id = keycloak_group.viewers.id
  role_ids = [
    keycloak_role.viewer.id,
    keycloak_role.temporal_read.id
  ]
}

# =============================================================================
# SSM Parameters for Realm Configuration
# =============================================================================

resource "aws_ssm_parameter" "keycloak_realm_name" {
  name        = "${local.ssm_prefix}/keycloak/realm_name"
  type        = "String"
  value       = local.keycloak_realm_name
  description = "Keycloak realm name for OIDC authentication"

  tags = local.common_tags
}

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

resource "aws_ssm_parameter" "keycloak_admin_password" {
  name        = "${local.ssm_prefix}/keycloak/admin_password"
  type        = "SecureString"
  value       = var.keycloak_admin_password
  description = "Keycloak admin password for provider authentication"

  tags = local.common_tags
}

# =============================================================================
# OIDC Endpoint SSM Parameters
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
# Outputs
# =============================================================================

output "keycloak_realm_id" {
  description = "Internal ID of the Keycloak realm"
  value       = keycloak_realm.riai.id
}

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
