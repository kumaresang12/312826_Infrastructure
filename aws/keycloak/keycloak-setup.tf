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
      # Step 1: Fix stale ASG attachment in state (if Foundation recreated the node group)
      if [ "${var.enable_alb_integration}" = "true" ]; then
        echo "Checking ASG attachment state..."
        ASG_NAME="${local.autoscaling_group_name}"
        
        # Get the ASG name from Terraform state
        STATE_ASG=$(tofu state show 'aws_autoscaling_attachment.keycloak[0]' 2>/dev/null | \
          grep 'autoscaling_group_name' | awk -F'"' '{print $2}' || echo "")
        
        if [ -n "$STATE_ASG" ] && [ "$STATE_ASG" != "$ASG_NAME" ]; then
          echo "⚠️  State has old ASG: $STATE_ASG"
          echo "Current ASG: $ASG_NAME"
          echo "Removing stale attachment from state..."
          tofu state rm 'aws_autoscaling_attachment.keycloak[0]' || true
          echo "Attachment removed from state - Terraform will recreate it"
        else
          echo "ASG attachment state is current"
        fi
      fi
      
      # Step 2: Wait for Target Group to have healthy targets (if ALB integration enabled)
      if [ "${var.enable_alb_integration}" = "true" ]; then
        echo "Waiting for Target Group to have healthy targets..."
        TG_ARN="${aws_lb_target_group.keycloak[0].arn}"
        
        MAX_TG_RETRIES=30
        TG_RETRY_COUNT=0
        
        while [ $TG_RETRY_COUNT -lt $MAX_TG_RETRIES ]; do
          HEALTHY_COUNT=$(aws elbv2 describe-target-health \
            --target-group-arn "$TG_ARN" \
            --region ${data.aws_region.current.name} \
            --query 'length(TargetHealthDescriptions[?TargetHealth.State==`healthy`])' \
            --output text 2>/dev/null || echo "0")
          
          if [ "$HEALTHY_COUNT" -gt "0" ]; then
            echo "Target Group has $HEALTHY_COUNT healthy target(s)"
            break
          else
            echo "Target Group has no healthy targets yet, attempt $((TG_RETRY_COUNT + 1))/$MAX_TG_RETRIES"
            TG_RETRY_COUNT=$((TG_RETRY_COUNT + 1))
            sleep 10
          fi
        done
        
        if [ "$HEALTHY_COUNT" -eq "0" ]; then
          echo "WARNING: Target Group has no healthy targets after $((MAX_TG_RETRIES * 10))s"
          echo "Continuing anyway - Keycloak may take longer to be ready..."
        fi
      fi
      
      # Step 3: Wait for Keycloak to be ready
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
  sso_oidc_provider_id        = trimspace(var.sso_oidc_provider_id)
  oidc_provider_name          = local.sso_oidc_provider_id != "" ? "accenture-oidc" : ""
  pkce_enabled                = local.sso_oidc_provider_id != ""
  force_mfa                   = !local.pkce_enabled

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
  # Also wait for ALB target group attachment to ensure Keycloak is reachable
  depends_on = [
    null_resource.keycloak_readiness,
    aws_autoscaling_attachment.keycloak[0]
  ]
}

# =============================================================================
# Realm User Profile
# =============================================================================

resource "keycloak_realm_user_profile" "riai_user_profile" {
  realm_id = keycloak_realm.riai.id

  ############# Username #############
  attribute {
    name         = "username"
    display_name = "$${username}"

    validator {
      name = "length"
      config = {
        min = "3"
        max = "255"
      }
    }

    validator {
      name = "username-prohibited-characters"
    }

    validator {
      name = "up-username-not-idn-homograph"
    }

    permissions {
      view = ["admin", "user"]
      edit = ["admin", "user"]
    }
  }

  ############# Email #############
  attribute {
    name         = "email"
    display_name = "$${email}"

    required_for_roles = ["user"]

    validator {
      name = "email"
    }

    validator {
      name = "length"
      config = {
        max = "255"
      }
    }

    permissions {
      view = ["admin", "user"]
      edit = ["admin", "user"]
    }
  }

  ############# First Name ############# 
  attribute {
    name         = "firstName"
    display_name = "$${firstName}"

    enabled_when_scope = []
    required_for_roles = ["user"]

    validator {
      name = "length"
      config = {
        max = "255"
      }
    }

    validator {
      name = "person-name-prohibited-characters"
    }

    permissions {
      view = ["admin", "user"]
      edit = ["admin", "user"]
    }
  }

  ############# Last Name #############
  attribute {
    name         = "lastName"
    display_name = "$${lastName}"
    
    enabled_when_scope = []
    required_for_roles = ["user"]

    validator {
      name = "length"
      config = {
        max = "255"
      }
    }

    validator {
      name = "person-name-prohibited-characters"
    }

    permissions {
      view = ["admin", "user"]
      edit = ["admin", "user"]
    }
  }

  ############# Job Title #############
  attribute {
    name         = "jobTitle"
    display_name = "Job Title"

    enabled_when_scope = []

    permissions {
      view = ["admin", "user"]
      edit = ["admin"]
    }
  }
}

# =============================================================================
# Custom First Broker Login Flow
# =============================================================================

resource "keycloak_authentication_flow" "riai_first_broker_login" {
  realm_id    = keycloak_realm.riai.id
  alias       = "riai first broker login"
  description = "RIAI copy of the default first broker login flow for IdP customization"
  provider_id = "basic-flow"
}

# Execution - Review Profile
resource "keycloak_authentication_execution" "riai_first_broker_login_review_profile" {
  realm_id          = keycloak_realm.riai.id
  parent_flow_alias = keycloak_authentication_flow.riai_first_broker_login.alias
  authenticator     = "idp-review-profile"
  requirement       = "REQUIRED"
  priority          = 10

  depends_on = [keycloak_authentication_flow.riai_first_broker_login]
}

resource "keycloak_authentication_execution_config" "riai_first_broker_login_review_profile" {
  realm_id     = keycloak_realm.riai.id
  execution_id = keycloak_authentication_execution.riai_first_broker_login_review_profile.id
  alias        = "riai review profile config"
  config = {
    "update.profile.on.first.login" = "missing"
  }
}

#Subflow - User Creation or Linking
resource "keycloak_authentication_subflow" "riai_user_creation_or_linking" {
  realm_id          = keycloak_realm.riai.id
  alias             = "riai user creation or linking"
  parent_flow_alias = keycloak_authentication_flow.riai_first_broker_login.alias
  provider_id       = "basic-flow"
  description       = "RIAI copy of the default user creation or linking subflow"
  requirement       = "REQUIRED"
  priority          = 20

  depends_on = [keycloak_authentication_execution.riai_first_broker_login_review_profile]
}

# Step - Create User If Unique
resource "keycloak_authentication_execution" "riai_create_user_if_unique" {
  realm_id          = keycloak_realm.riai.id
  parent_flow_alias = keycloak_authentication_subflow.riai_user_creation_or_linking.alias
  authenticator     = "idp-create-user-if-unique"
  requirement       = "ALTERNATIVE"
  priority          = 10

  depends_on = [keycloak_authentication_subflow.riai_user_creation_or_linking]
}

resource "keycloak_authentication_execution_config" "riai_create_user_if_unique" {
  realm_id     = keycloak_realm.riai.id
  execution_id = keycloak_authentication_execution.riai_create_user_if_unique.id
  alias        = "riai create unique user config"
  config = {
    "require.password.update.after.registration" = "false"
  }
}

# Subflow - Handle Existing Account
resource "keycloak_authentication_subflow" "riai_handle_existing_account" {
  realm_id          = keycloak_realm.riai.id
  alias             = "riai handle existing account"
  parent_flow_alias = keycloak_authentication_subflow.riai_user_creation_or_linking.alias
  provider_id       = "basic-flow"
  description       = "RIAI copy of the default existing-account handling subflow"
  requirement       = "ALTERNATIVE"
  priority          = 20

  depends_on = [keycloak_authentication_execution.riai_create_user_if_unique]
}

# Step - Automatically set existing users
resource "keycloak_authentication_execution" "riai_set_existing_user" {
  realm_id          = keycloak_realm.riai.id
  parent_flow_alias = keycloak_authentication_subflow.riai_handle_existing_account.alias
  authenticator     = "idp-auto-link"
  requirement       = "REQUIRED"
  priority          = 10

  depends_on = [keycloak_authentication_subflow.riai_handle_existing_account]
}

# Step - Confirm Linking Existing Account
resource "keycloak_authentication_execution" "riai_confirm_link" {
  realm_id          = keycloak_realm.riai.id
  parent_flow_alias = keycloak_authentication_subflow.riai_handle_existing_account.alias
  authenticator     = "idp-confirm-link"
  requirement       = "ALTERNATIVE"
  priority          = 20

  depends_on = [keycloak_authentication_execution.riai_set_existing_user]
}


resource "keycloak_authentication_subflow" "riai_first_broker_login_conditional_organization" {
  realm_id          = keycloak_realm.riai.id
  alias             = "riai first broker login - conditional organization"
  parent_flow_alias = keycloak_authentication_flow.riai_first_broker_login.alias
  provider_id       = "basic-flow"
  description       = "RIAI copy of the default organization onboarding subflow"
  requirement       = "CONDITIONAL"
  priority          = 50

  depends_on = [keycloak_authentication_subflow.riai_user_creation_or_linking]
}

resource "keycloak_authentication_execution" "riai_first_broker_login_conditional_organization_check" {
  realm_id          = keycloak_realm.riai.id
  parent_flow_alias = keycloak_authentication_subflow.riai_first_broker_login_conditional_organization.alias
  authenticator     = "conditional-user-configured"
  requirement       = "REQUIRED"
  priority          = 10

  depends_on = [keycloak_authentication_subflow.riai_first_broker_login_conditional_organization]
}

resource "keycloak_authentication_execution" "riai_first_broker_login_add_organization_member" {
  realm_id          = keycloak_realm.riai.id
  parent_flow_alias = keycloak_authentication_subflow.riai_first_broker_login_conditional_organization.alias
  authenticator     = "idp-add-organization-member"
  requirement       = "REQUIRED"
  priority          = 20

  depends_on = [keycloak_authentication_execution.riai_first_broker_login_conditional_organization_check]
}

# =============================================================================
# Identity Providers (OpenID Connect v1.0)
# =============================================================================

resource "keycloak_oidc_identity_provider" "external_oidc" {
  count = local.sso_oidc_provider_id != "" ? 1 : 0

  realm                         = keycloak_realm.riai.id
  alias                         = var.oidc_identity_provider_alias
  display_name                  = var.oidc_identity_provider_display_name
  authorization_url             = "https://login.microsoftonline.com/${local.sso_oidc_provider_id}/oauth2/v2.0/authorize"
  token_url                     = "https://login.microsoftonline.com/${local.sso_oidc_provider_id}/oauth2/v2.0/token"
  logout_url                    = "https://login.microsoftonline.com/${local.sso_oidc_provider_id}/oauth2/v2.0/logout"
  user_info_url                 = "https://graph.microsoft.com/oidc/userinfo"
  jwks_url                      = "https://login.microsoftonline.com/${local.sso_oidc_provider_id}/discovery/v2.0/keys"
  client_id                     = var.oidc_identity_provider_client_id
  client_secret                 = var.oidc_identity_provider_client_secret
  validate_signature            = true
  store_token                   = true
  add_read_token_role_on_create = true
  disable_user_info             = true
  disable_type_claim_check      = true
  backchannel_supported         = false
  first_broker_login_flow_alias = keycloak_authentication_flow.riai_first_broker_login.alias
  sync_mode                     = var.oidc_identity_provider_sync_mode
  default_scopes                = "openid api://${var.oidc_identity_provider_client_id}/${var.oidc_identity_provider_scopes}"
  extra_config = {
    clientAuthMethod    = var.oidc_identity_provider_client_auth_method
    isAccessTokenJWT    = "true"  
  }

  depends_on = [keycloak_authentication_execution.riai_first_broker_login_add_organization_member]
}

resource "keycloak_attribute_importer_identity_provider_mapper" "external_oidc_job_title" {
  count = local.sso_oidc_provider_id != "" ? 1 : 0

  realm                   = keycloak_realm.riai.id
  name                    = "job-title-attribute-importer"
  identity_provider_alias = var.oidc_identity_provider_alias
  claim_name              = "jobTitle"
  user_attribute          = "jobTitle"

  extra_config = {
    syncMode = "FORCE"
  }

  depends_on = [keycloak_oidc_identity_provider.external_oidc]
}

resource "keycloak_attribute_importer_identity_provider_mapper" "external_oidc_first_name" {
  count = local.sso_oidc_provider_id != "" ? 1 : 0
 
  realm                   = keycloak_realm.riai.id
  name                    = "first-name-attribute-importer"
  identity_provider_alias = var.oidc_identity_provider_alias
  claim_name              = "given_name"
  user_attribute          = "firstName"
 
  extra_config = {
    syncMode = "FORCE"
  }
 
  depends_on = [keycloak_oidc_identity_provider.external_oidc]
}
 
resource "keycloak_attribute_importer_identity_provider_mapper" "external_oidc_last_name" {
  count = local.sso_oidc_provider_id != "" ? 1 : 0
 
  realm                   = keycloak_realm.riai.id
  name                    = "last-name-attribute-importer"
  identity_provider_alias = var.oidc_identity_provider_alias
  claim_name              = "family_name"
  user_attribute          = "lastName"
 
  extra_config = {
    syncMode = "FORCE"
  }
 
  depends_on = [keycloak_oidc_identity_provider.external_oidc]
}

resource "keycloak_attribute_importer_identity_provider_mapper" "external_oidc_oid" {
  count = local.sso_oidc_provider_id != "" ? 1 : 0
 
  realm                   = keycloak_realm.riai.id
  name                    = "oid-attribute-importer"
  identity_provider_alias = var.oidc_identity_provider_alias
  claim_name              = "oid"
  user_attribute          = "oid"
 
  extra_config = {
    syncMode = "FORCE"
  }
 
  depends_on = [keycloak_oidc_identity_provider.external_oidc]
}

resource "keycloak_user_template_importer_identity_provider_mapper" "external_oidc_user_oid_template" {
  count = local.sso_oidc_provider_id != "" ? 1 : 0

  realm                   = keycloak_realm.riai.id
  name                    = "user-oid-template-importer"
  identity_provider_alias = var.oidc_identity_provider_alias
  template                = "$${CLAIM.oid}"

  extra_config = {
    syncMode = "FORCE"
    target   = "BROKER_ID"
  }

  depends_on = [keycloak_oidc_identity_provider.external_oidc]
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

# =============================================================================
# Default Realm Roles
# =============================================================================

resource "keycloak_default_roles" "default_roles" {
  realm_id      = keycloak_realm.riai.id
  default_roles = [
    "offline_access",
    "uma_authorization", 
    keycloak_role.viewer.name,
    "account/manage-account",
    "account/view-profile",
    "realm-management/query-groups",
    "realm-management/query-users",
    "realm-management/view-users"
  ]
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

resource "aws_ssm_parameter" "keycloak_oidc_provider" {
  name        = "${local.ssm_prefix}/keycloak/oidc_provider"
  type        = "String"
  value       = local.oidc_provider_name
  description = "External OIDC provider name for product mapper configuration"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_pkce_enabled" {
  name        = "${local.ssm_prefix}/keycloak/pkce_enabled"
  type        = "String"
  value       = local.pkce_enabled ? "true" : "false"
  description = "Whether PKCE S256 should be enforced for product clients"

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
