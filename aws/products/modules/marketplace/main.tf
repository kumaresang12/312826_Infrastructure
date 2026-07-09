# =============================================================================
# Marketplace Submodule - Main Configuration
# =============================================================================
# This submodule creates the Keycloak OIDC client and related configuration
# for the Marketplace application.
# =============================================================================

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    keycloak = {
      source  = "keycloak/keycloak"
      version = "~> 5.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }
}

# =============================================================================
# authorized_accenture_eso role lookup (temporary)
# =============================================================================

data "keycloak_role" "authorized_accenture_eso" {
  realm_id = var.keycloak_realm_name
  name     = local.authorized_idp_role_name
}

# =============================================================================
# Local Values
# =============================================================================

locals {
  ssm_prefix = "/${var.environment_name}/riai"

  # IDP access gate role name — derived from the IDP alias
  authorized_idp_role_name = "authorized_${var.oidc_identity_provider_alias}"

  # Marketplace external URL
  marketplace_external_url = var.environment_base_url != "" ? "${var.environment_base_url}${var.marketplace_path}" : ""
  # Marketplace Keycloak role/group names
  marketplace_admin_role       = "${var.keycloak_name_prefix}-marketplace-${var.keycloak_name_env_code}-admin"
  marketplace_admin_group      = "${var.keycloak_name_prefix}-marketplace-${var.keycloak_name_env_code}-admin"
  marketplace_contributor_role = "${var.keycloak_name_prefix}-marketplace-${var.keycloak_name_env_code}-contributor"
  marketplace_contributor_group = "${var.keycloak_name_prefix}-marketplace-${var.keycloak_name_env_code}-contributor"
  marketplace_reviewer_role    = "${var.keycloak_name_prefix}-marketplace-${var.keycloak_name_env_code}-reviewer"
  marketplace_reviewer_group   = "${var.keycloak_name_prefix}-marketplace-${var.keycloak_name_env_code}-reviewer"
  marketplace_user_role        = "${var.keycloak_name_prefix}-marketplace-${var.keycloak_name_env_code}-user"
  marketplace_user_group       = "${var.keycloak_name_prefix}-marketplace-${var.keycloak_name_env_code}-user"

  # New groups: <clientname>-<groupname> (no env suffix)
  # Entra Roles claim value: <clientname>-<groupname>-<environment_name>
  marketplace_admin_new_group             = "marketplace-admin"
  marketplace_admin_new_entra_claim       = "marketplace-admin-${var.environment_name}"
  marketplace_contributor_new_group       = "marketplace-contributor"
  marketplace_contributor_new_entra_claim = "marketplace-contributor-${var.environment_name}"
  marketplace_reviewer_new_group          = "marketplace-reviewer"
  marketplace_reviewer_new_entra_claim    = "marketplace-reviewer-${var.environment_name}"
  marketplace_user_new_group              = "marketplace-user"
  marketplace_user_new_entra_claim        = "marketplace-user-${var.environment_name}"

  # Module-specific tags
  module_tags = merge(var.tags, {
    Application = "marketplace"
  })
}

resource "keycloak_role" "marketplace_admin" {
  realm_id    = var.keycloak_realm_name
  name        = local.marketplace_admin_role
  description = "Realm role for Marketplace admins"
}

resource "keycloak_group" "marketplace_admin" {
  realm_id = var.keycloak_realm_name
  name     = local.marketplace_admin_group
}

resource "keycloak_group_roles" "marketplace_admin" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.marketplace_admin.id
  role_ids = [
    keycloak_role.marketplace_admin.id,
    keycloak_role.marketplace_admin_client.id,
    keycloak_role.marketplace_backend_admin.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_role" "marketplace_contributor" {
  realm_id    = var.keycloak_realm_name
  name        = local.marketplace_contributor_role
  description = "Realm role for Marketplace contributors"
}

resource "keycloak_group" "marketplace_contributor" {
  realm_id = var.keycloak_realm_name
  name     = local.marketplace_contributor_group
}

resource "keycloak_group_roles" "marketplace_contributor" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.marketplace_contributor.id
  role_ids = [
    keycloak_role.marketplace_contributor.id,
    keycloak_role.marketplace_contributor_client.id,
    keycloak_role.marketplace_backend_contributor.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_role" "marketplace_reviewer" {
  realm_id    = var.keycloak_realm_name
  name        = local.marketplace_reviewer_role
  description = "Realm role for Marketplace reviewers"
}

resource "keycloak_group" "marketplace_reviewer" {
  realm_id = var.keycloak_realm_name
  name     = local.marketplace_reviewer_group
}

resource "keycloak_group_roles" "marketplace_reviewer" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.marketplace_reviewer.id
  role_ids = [
    keycloak_role.marketplace_reviewer.id,
    keycloak_role.marketplace_reviewer_client.id,
    keycloak_role.marketplace_backend_reviewer.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_role" "marketplace_user" {
  realm_id    = var.keycloak_realm_name
  name        = local.marketplace_user_role
  description = "Realm role for Marketplace users"
}

resource "keycloak_group" "marketplace_user" {
  realm_id = var.keycloak_realm_name
  name     = local.marketplace_user_group
}

resource "keycloak_group_roles" "marketplace_user" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.marketplace_user.id
  role_ids = [
    keycloak_role.marketplace_user.id,
    keycloak_role.marketplace_user_client.id,
    keycloak_role.marketplace_backend_user.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_custom_identity_provider_mapper" "marketplace_admin" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.marketplace_admin_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.marketplace_admin_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.marketplace_admin_group
      }
    ])
  }

  depends_on = [
    keycloak_group.marketplace_admin
  ]
}

resource "keycloak_custom_identity_provider_mapper" "marketplace_contributor" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.marketplace_contributor_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.marketplace_contributor_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.marketplace_contributor_group
      }
    ])
  }

  depends_on = [
    keycloak_group.marketplace_contributor
  ]
}

resource "keycloak_custom_identity_provider_mapper" "marketplace_reviewer" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.marketplace_reviewer_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.marketplace_reviewer_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.marketplace_reviewer_group
      }
    ])
  }

  depends_on = [
    keycloak_group.marketplace_reviewer
  ]
}

resource "keycloak_custom_identity_provider_mapper" "marketplace_user" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.marketplace_user_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.marketplace_user_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.marketplace_user_group
      }
    ])
  }

  depends_on = [
    keycloak_group.marketplace_user
  ]
}

# =============================================================================
# New Groups for Granular Environment Access
# Format: <clientname>-<groupname>-<environment_name>
# Old groups are preserved. The same-name realm role is NOT assigned to new groups.
# =============================================================================

resource "keycloak_group" "marketplace_admin_new" {
  realm_id = var.keycloak_realm_name
  name     = local.marketplace_admin_new_group
}

resource "keycloak_group_roles" "marketplace_admin_new" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.marketplace_admin_new.id
  role_ids = [
    keycloak_role.marketplace_admin_client.id,
    keycloak_role.marketplace_backend_admin.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_custom_identity_provider_mapper" "marketplace_admin_new" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.marketplace_admin_new_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.marketplace_admin_new_group}"
    claims = jsonencode([{ key = "roles", value = local.marketplace_admin_new_entra_claim }])
  }

  depends_on = [keycloak_group.marketplace_admin_new]
}

resource "keycloak_group" "marketplace_contributor_new" {
  realm_id = var.keycloak_realm_name
  name     = local.marketplace_contributor_new_group
}

resource "keycloak_group_roles" "marketplace_contributor_new" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.marketplace_contributor_new.id
  role_ids = [
    keycloak_role.marketplace_contributor_client.id,
    keycloak_role.marketplace_backend_contributor.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_custom_identity_provider_mapper" "marketplace_contributor_new" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.marketplace_contributor_new_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.marketplace_contributor_new_group}"
    claims = jsonencode([{ key = "roles", value = local.marketplace_contributor_new_entra_claim }])
  }

  depends_on = [keycloak_group.marketplace_contributor_new]
}

resource "keycloak_group" "marketplace_reviewer_new" {
  realm_id = var.keycloak_realm_name
  name     = local.marketplace_reviewer_new_group
}

resource "keycloak_group_roles" "marketplace_reviewer_new" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.marketplace_reviewer_new.id
  role_ids = [
    keycloak_role.marketplace_reviewer_client.id,
    keycloak_role.marketplace_backend_reviewer.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_custom_identity_provider_mapper" "marketplace_reviewer_new" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.marketplace_reviewer_new_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.marketplace_reviewer_new_group}"
    claims = jsonencode([{ key = "roles", value = local.marketplace_reviewer_new_entra_claim }])
  }

  depends_on = [keycloak_group.marketplace_reviewer_new]
}

resource "keycloak_group" "marketplace_user_new" {
  realm_id = var.keycloak_realm_name
  name     = local.marketplace_user_new_group
}

resource "keycloak_group_roles" "marketplace_user_new" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.marketplace_user_new.id
  role_ids = [
    keycloak_role.marketplace_user_client.id,
    keycloak_role.marketplace_backend_user.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_custom_identity_provider_mapper" "marketplace_user_new" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.marketplace_user_new_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.marketplace_user_new_group}"
    claims = jsonencode([{ key = "roles", value = local.marketplace_user_new_entra_claim }])
  }

  depends_on = [keycloak_group.marketplace_user_new]
}

# =============================================================================
# Keycloak OIDC Public Client for Marketplace
# =============================================================================

resource "keycloak_openid_client" "marketplace" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id

  name        = "Marketplace Application"
  description = "Public OIDC client for Marketplace SPA"
  enabled     = true

  # Public client - no client secret (suitable for SPAs)
  access_type                  = "PUBLIC"
  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  service_accounts_enabled     = false

  # Disable full scope, roles are assigned via keycloak_generic_role_mapper
  full_scope_allowed = false

  # PKCE is required for public clients
  pkce_code_challenge_method = "S256"

  root_url = var.environment_base_url

  valid_redirect_uris = [
    "${local.marketplace_external_url}/*",
    "${local.marketplace_external_url}/callback",
    "${local.marketplace_external_url}/silent-renew",
    "${var.environment_base_url}/*"
  ]

  web_origins = [
    local.marketplace_external_url,
    var.environment_base_url
  ]

  valid_post_logout_redirect_uris = [
    "${local.marketplace_external_url}/*",
    "${var.environment_base_url}/*"
  ]

  login_theme = ""
}

# =============================================================================
# Protocol Mappers for Marketplace Client
# =============================================================================

resource "keycloak_openid_user_realm_role_protocol_mapper" "marketplace_realm_roles" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.marketplace.id
  name      = "realm-roles"

  claim_name          = "roles"
  multivalued         = true
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_group_membership_protocol_mapper" "marketplace_groups" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.marketplace.id
  name      = "groups"

  claim_name          = "groups"
  full_path           = false
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "marketplace_username" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.marketplace.id
  name      = "username"

  user_attribute      = "username"
  claim_name          = "preferred_username"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "marketplace_email" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.marketplace.id
  name      = "email"

  user_attribute      = "email"
  claim_name          = "email"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

# =============================================================================
# Keycloak OIDC Confidential Client for Marketplace Backend
# =============================================================================

resource "keycloak_openid_client" "marketplace_backend" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id_backend

  name        = "Marketplace Backend Application"
  description = "Confidential OIDC client for Marketplace Backend"
  enabled     = true

  # Confidential client - has client secret
  access_type                  = "CONFIDENTIAL"
  standard_flow_enabled        = false
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  service_accounts_enabled     = true
  
  # Disable full scope, roles are assigned via keycloak_generic_role_mapper
  full_scope_allowed = false

  authorization {
    policy_enforcement_mode          = "ENFORCING"
  }

  # Enable Standard Token Exchange
  standard_token_exchange_enabled = true

  valid_redirect_uris = []
  web_origins         = []
}

# =============================================================================
# Client Roles for Marketplace
# =============================================================================

resource "keycloak_role" "marketplace_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.marketplace.id
  name        = "manager"
  description = "Manager role for Marketplace application"
}

resource "keycloak_role" "marketplace_admin_client" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.marketplace.id
  name        = "admin"
  description = "Admin role for Marketplace application"
}

resource "keycloak_role" "marketplace_contributor_client" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.marketplace.id
  name        = "contributor"
  description = "Contributor role for Marketplace application"
}

resource "keycloak_role" "marketplace_reviewer_client" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.marketplace.id
  name        = "reviewer"
  description = "Reviewer role for Marketplace application"
}

resource "keycloak_role" "marketplace_user_client" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.marketplace.id
  name        = "user"
  description = "User role for Marketplace application"
}

resource "keycloak_role" "marketplace_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.marketplace.id
  name        = "viewer"
  description = "Viewer role for Marketplace application"
}

# =============================================================================
# Client Roles for Marketplace Backend
# =============================================================================

resource "keycloak_role" "marketplace_backend_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.marketplace_backend.id
  name        = "manager"
  description = "Manager role for Marketplace Backend application"
}

resource "keycloak_role" "marketplace_backend_admin" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.marketplace_backend.id
  name        = "admin"
  description = "Admin role for Marketplace Backend application"
}

resource "keycloak_role" "marketplace_backend_contributor" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.marketplace_backend.id
  name        = "contributor"
  description = "Contributor role for Marketplace Backend application"
}

resource "keycloak_role" "marketplace_backend_reviewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.marketplace_backend.id
  name        = "reviewer"
  description = "Reviewer role for Marketplace Backend application"
}

resource "keycloak_role" "marketplace_backend_user" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.marketplace_backend.id
  name        = "user"
  description = "User role for Marketplace Backend application"
}

resource "keycloak_role" "marketplace_backend_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.marketplace_backend.id
  name        = "viewer"
  description = "Viewer role for Marketplace Backend application"
}

# =============================================================================
# Role Mappers - Add Marketplace Backend roles to Marketplace Web client scope
# =============================================================================

resource "keycloak_generic_role_mapper" "marketplace_web_backend_manager" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.marketplace.id
  role_id   = keycloak_role.marketplace_backend_manager.id
}

resource "keycloak_generic_role_mapper" "marketplace_web_backend_admin" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.marketplace.id
  role_id   = keycloak_role.marketplace_backend_admin.id
}

resource "keycloak_generic_role_mapper" "marketplace_web_backend_contributor" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.marketplace.id
  role_id   = keycloak_role.marketplace_backend_contributor.id
}

resource "keycloak_generic_role_mapper" "marketplace_web_backend_reviewer" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.marketplace.id
  role_id   = keycloak_role.marketplace_backend_reviewer.id
}

resource "keycloak_generic_role_mapper" "marketplace_web_backend_user" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.marketplace.id
  role_id   = keycloak_role.marketplace_backend_user.id
}

resource "keycloak_generic_role_mapper" "marketplace_web_backend_viewer" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.marketplace.id
  role_id   = keycloak_role.marketplace_backend_viewer.id
}

# =============================================================================
# Hardcoded Claim Mappers - Region
# =============================================================================

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "marketplace_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.marketplace.id
  name      = "region"

  claim_name       = "region"

  # TODO This is just a placeholder, we will need a variable(s) for it
  claim_value      = var.aws_region
  
  claim_value_type = "String"

  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = false
}

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "marketplace_backend_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.marketplace_backend.id
  name      = "region"

  claim_name       = "region"
  
  # TODO This is just a placeholder, we will need a variable(s) for it
  claim_value      = var.aws_region
  
  claim_value_type = "String"

  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = false
}

# =============================================================================
# SSM Parameters for Marketplace
# =============================================================================

resource "aws_ssm_parameter" "marketplace_client_id" {
  name        = "${local.ssm_prefix}/marketplace/keycloak/client_id"
  type        = "String"
  value       = keycloak_openid_client.marketplace.client_id
  description = "Keycloak client ID for Marketplace (public client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "marketplace_backend_client_id" {
  name        = "${local.ssm_prefix}/marketplace/keycloak/backend_client_id"
  type        = "String"
  value       = keycloak_openid_client.marketplace_backend.client_id
  description = "Keycloak client ID for marketplace backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "marketplace_backend_client_secret" {
  name        = "${local.ssm_prefix}/marketplace/keycloak/backend_client_secret"
  type        = "SecureString"
  value       = keycloak_openid_client.marketplace_backend.client_secret
  description = "Keycloak client secret for marketplace backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "marketplace_keycloak_realm" {
  name        = "${local.ssm_prefix}/marketplace/keycloak/realm"
  type        = "String"
  value       = var.keycloak_realm_name
  description = "Keycloak realm for Marketplace"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "marketplace_keycloak_url" {
  name        = "${local.ssm_prefix}/marketplace/keycloak/url"
  type        = "String"
  value       = var.keycloak_external_url
  description = "Keycloak URL for Marketplace"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "marketplace_external_url" {
  count = local.marketplace_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/marketplace/external_url"
  type        = "String"
  value       = local.marketplace_external_url
  description = "Marketplace external URL"

  tags = local.module_tags
}

# =============================================================================
# ALB Listener Rule - /.well-known/*/riai/marketplace-neumcp*
# =============================================================================
# Routes .well-known requests with /riai/marketplace-neumcp suffix to NGINX.
# Other services' .well-known paths (e.g., /.well-known/*/litellm/*) are unaffected.
# =============================================================================

resource "aws_lb_listener_rule" "well_known_marketplace" {
  count = var.alb_https_listener_arn != "" && var.nginx_ingress_target_group_arn != "" ? 1 : 0

  listener_arn = var.alb_https_listener_arn
  priority     = 400

  action {
    type             = "forward"
    target_group_arn = var.nginx_ingress_target_group_arn
  }

  condition {
    path_pattern {
      values = ["/.well-known/*/riai/marketplace-neumcp*"]
    }
  }

  tags = merge(var.tags, {
    Name = "${var.name_prefix}-well-known-marketplace"
  })
}
