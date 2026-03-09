# =============================================================================
# Keycloak Realm Setup
# =============================================================================
# This file manages the complete Keycloak realm configuration:
# - Variables for realm configuration
# - Health check to ensure Keycloak is ready before realm creation
# - Realm creation using the keycloak/keycloak OpenTofu provider
# - Realm roles and groups for RBAC
# - SSM parameters for downstream services
#
# Note: OIDC clients (e.g., for Temporal) are created by downstream services
# using the keycloak/keycloak OpenTofu provider with credentials stored in SSM.
# =============================================================================

# =============================================================================
# Keycloak Readiness Check
# =============================================================================
# This resource ensures Keycloak is fully operational before attempting to
# create the realm. It polls the health endpoint until Keycloak responds.
# This is necessary because:
# 1. kubectl_manifest.keycloak_deployment only ensures the manifest is applied
# 2. With initial_login = false, the provider doesn't verify connectivity
# 3. Keycloak takes time to start, connect to Aurora, and become ready
# =============================================================================

resource "null_resource" "keycloak_readiness" {
  triggers = {
    deployment_id = kubectl_manifest.keycloak_deployment.id
  }

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    command     = <<-EOT
      echo "Waiting for Keycloak to be ready at ${local.keycloak_external_url}..."
      
      MAX_RETRIES=60
      RETRY_INTERVAL=10
      RETRY_COUNT=0
      
      while [ $RETRY_COUNT -lt $MAX_RETRIES ]; do
        # Try to reach Keycloak health endpoint
        HTTP_CODE=$(curl -s -o /dev/null -w "%%{http_code}" \
          --connect-timeout 5 \
          --max-time 10 \
          "${local.keycloak_external_url}/health/ready" 2>/dev/null || echo "000")
        
        if [ "$HTTP_CODE" = "200" ]; then
          echo "Keycloak is ready (HTTP $HTTP_CODE)"
          
          # Additional check: verify admin console is accessible
          ADMIN_CODE=$(curl -s -o /dev/null -w "%%{http_code}" \
            --connect-timeout 5 \
            --max-time 10 \
            "${local.keycloak_external_url}/admin/master/console/" 2>/dev/null || echo "000")
          
          if [ "$ADMIN_CODE" = "200" ] || [ "$ADMIN_CODE" = "302" ]; then
            echo "Keycloak admin console is accessible (HTTP $ADMIN_CODE)"
            exit 0
          else
            echo "Admin console not ready yet (HTTP $ADMIN_CODE), continuing to wait..."
          fi
        else
          echo "Keycloak not ready yet (HTTP $HTTP_CODE), attempt $((RETRY_COUNT + 1))/$MAX_RETRIES"
        fi
        
        RETRY_COUNT=$((RETRY_COUNT + 1))
        sleep $RETRY_INTERVAL
      done
      
      echo "ERROR: Keycloak did not become ready within $((MAX_RETRIES * RETRY_INTERVAL)) seconds"
      exit 1
    EOT
  }

  depends_on = [kubectl_manifest.keycloak_deployment]
}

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

  # Default Client Scopes (Keycloak defaults - prevents drift)
  default_default_client_scopes  = ["acr", "email", "profile", "roles", "web-origins"]
  default_optional_client_scopes = ["address", "microprofile-jwt", "offline_access", "phone"]

  # Registration Settings
  registration_allowed           = false
  registration_email_as_username = false
  remember_me                    = true
  verify_email                   = false
  login_with_email_allowed       = true
  duplicate_emails_allowed       = false
  reset_password_allowed         = true
  edit_username_allowed          = false

  # Password Policy
  password_policy = "length(12) and upperCase(1) and lowerCase(1) and digits(1) and specialChars(1) and notUsername"

  # Token Lifespans
  access_token_lifespan                    = "5m"
  access_token_lifespan_for_implicit_flow  = "15m"
  sso_session_idle_timeout                 = "30m"
  sso_session_max_lifespan                 = "10h"
  offline_session_idle_timeout             = "720h"
  offline_session_max_lifespan_enabled     = false
  access_code_lifespan                     = "1m"
  access_code_lifespan_user_action         = "5m"
  access_code_lifespan_login               = "30m"
  action_token_generated_by_admin_lifespan = "12h"
  action_token_generated_by_user_lifespan  = "5m"

  # Internationalization
  internationalization {
    supported_locales = ["en"]
    default_locale    = "en"
  }

  # Security Headers and Brute Force Detection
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

  # Ignore changes to default client scopes - Keycloak provider doesn't track these in state
  lifecycle {
    ignore_changes = [
      default_default_client_scopes,
      default_optional_client_scopes
    ]
  }

  # Wait for Keycloak to be fully operational before creating realm
  depends_on = [null_resource.keycloak_readiness]
}

# =============================================================================
# Identity Providers (OpenID Connect v1.0)
# =============================================================================

resource "keycloak_oidc_identity_provider" "external_oidc" {
  count = var.enable_oidc_identity_provider ? 1 : 0

  realm             = keycloak_realm.riai.id
  alias             = var.oidc_identity_provider_alias
  display_name      = local.resolved_oidc_identity_provider_display_name
  enabled           = local.resolved_oidc_identity_provider_enabled
  authorization_url = local.resolved_oidc_identity_provider_authorization_url
  token_url         = local.resolved_oidc_identity_provider_token_url
  user_info_url     = local.resolved_oidc_identity_provider_user_info_url
  jwks_url          = local.resolved_oidc_identity_provider_jwks_url
  issuer            = local.resolved_oidc_identity_provider_issuer
  logout_url        = local.resolved_oidc_identity_provider_logout_url
  client_id         = local.resolved_oidc_identity_provider_client_id
  client_secret     = local.resolved_oidc_identity_provider_client_secret
  default_scopes    = local.resolved_oidc_identity_provider_default_scopes
  sync_mode         = local.resolved_oidc_identity_provider_sync_mode
  hide_on_login_page = local.resolved_oidc_identity_provider_hide_on_login_page

  extra_config = {
    clientAuthMethod = local.resolved_oidc_identity_provider_client_auth_method
  }

  depends_on = [keycloak_realm.riai]
}

resource "keycloak_attribute_to_role_identity_provider_mapper" "external_oidc_realm_roles" {
  for_each = var.enable_oidc_identity_provider && var.oidc_identity_provider_enable_role_mappers ? {
    admin = {
      role_name   = "admin"
      claim_value = "admin"
    }
    developer = {
      role_name   = "developer"
      claim_value = "developer"
    }
    viewer = {
      role_name   = "viewer"
      claim_value = "viewer"
    }
    canvas_admin = {
      role_name   = "canvas-admin"
      claim_value = "canvas-admin"
    }
  } : {}

  realm                   = keycloak_realm.riai.id
  name                    = "external-oidc-${each.key}-role-mapper"
  identity_provider_alias = keycloak_oidc_identity_provider.external_oidc[0].alias
  role                    = each.value.role_name
  claim_name              = var.oidc_identity_provider_roles_claim_name
  claim_value             = each.value.claim_value

  extra_config = {
    syncMode = var.oidc_identity_provider_mapper_sync_mode
  }

  depends_on = [
    keycloak_oidc_identity_provider.external_oidc,
    keycloak_role.admin,
    keycloak_role.developer,
    keycloak_role.viewer,
    keycloak_role.canvas-admin
  ]
}

resource "keycloak_custom_identity_provider_mapper" "external_oidc_groups" {
  for_each = var.enable_oidc_identity_provider && var.oidc_identity_provider_enable_group_mappers ? {
    platform_admins = {
      mapper_name = "external-oidc-platform-admins-group-mapper"
      group_path  = "/platform-admins"
      claim_value = "platform-admins"
    }
    developers = {
      mapper_name = "external-oidc-developers-group-mapper"
      group_path  = "/developers"
      claim_value = "developers"
    }
    viewers = {
      mapper_name = "external-oidc-viewers-group-mapper"
      group_path  = "/viewers"
      claim_value = "viewers"
    }
    canvas_admins = {
      mapper_name = "external-oidc-canvas-admins-group-mapper"
      group_path  = "/canvas-admins"
      claim_value = "canvas-admins"
    }
  } : {}

  realm                    = keycloak_realm.riai.id
  name                     = each.value.mapper_name
  identity_provider_alias  = keycloak_oidc_identity_provider.external_oidc[0].alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = each.value.group_path
    claims = jsonencode([
      {
        key   = var.oidc_identity_provider_groups_claim_name
        value = each.value.claim_value
      }
    ])
  }

  depends_on = [
    keycloak_oidc_identity_provider.external_oidc,
    keycloak_group.platform_admins,
    keycloak_group.developers,
    keycloak_group.viewers,
    keycloak_group.canvas_admins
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

resource "keycloak_role" "canvas_admin" {
  realm_id    = keycloak_realm.riai.id
  name        = "canvas-admin"
  description = "Role for Canvas application access"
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
    keycloak_role.admin.id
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
    keycloak_role.developer.id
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
    keycloak_role.viewer.id
  ]
}

resource "keycloak_group" "canvas_admins" {
  realm_id = keycloak_realm.riai.id
  name     = "canvas-admins"
}

resource "keycloak_group_roles" "canvas_admins_roles" {
  realm_id = keycloak_realm.riai.id
  group_id = keycloak_group.canvas_admins.id
  role_ids = [
    keycloak_role.canvas_admin.id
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
