# =============================================================================
# Canvas Submodule - Main Configuration
# =============================================================================
# This submodule creates the Keycloak OIDC client and related configuration
# for the Canvas application.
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
  }
}

# =============================================================================
# Local Values
# =============================================================================

# authorized_accenture_eso role lookup (temporary)
data "keycloak_role" "authorized_accenture_eso" {
  realm_id = var.keycloak_realm_name
  name     = local.authorized_idp_role_name
}

locals {
  ssm_prefix = "/${var.environment_name}/riai"

  # IDP access gate role name — derived from the IDP alias
  authorized_idp_role_name = "authorized_${var.oidc_identity_provider_alias}"

  # Canvas external URL
  canvas_external_url = var.environment_base_url != "" ? "${var.environment_base_url}${var.canvas_path}" : ""
  # Canvas Keycloak role/group names
  canvas_project_owner_role = "${var.keycloak_name_prefix}-canvas-${var.keycloak_name_env_code}-project_owner"
  canvas_project_owners_grp = "${var.keycloak_name_prefix}-canvas-${var.keycloak_name_env_code}-project_owner"

  # New group: <clientname>-<groupname>-<environment_name>
  # New group: <clientname>-<groupname> (no env suffix)
  # Entra Roles claim value: <clientname>-<groupname>-<environment_name> (uses hyphens)
  canvas_project_owners_new_grp         = "canvas-project_owner"
  canvas_project_owners_new_entra_claim = "canvas-project-owner-${var.environment_name}"
  # S3 bucket for builder agent artifacts
  builder_agent_artifacts_bucket = "riai-${var.environment_name}-builder-agent-artifacts"
  # Module-specific tags
  module_tags = merge(var.tags, {
    Application = "canvas"
  })
}


# =============================================================================
# Canvas Realm Role, Group, and External OIDC Mappers
# =============================================================================

resource "keycloak_role" "canvas_project_owner" {
  realm_id    = var.keycloak_realm_name
  name        = local.canvas_project_owner_role
  description = "Role for Canvas project ownership and management"
}


resource "keycloak_group" "canvas_project_owners" {
  realm_id = var.keycloak_realm_name
  name     = local.canvas_project_owners_grp
}

resource "keycloak_group_roles" "canvas_project_owners_roles" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.canvas_project_owners.id
  role_ids = [
    keycloak_role.canvas_project_owner.id,
    keycloak_role.canvas_manager.id,
    keycloak_role.canvas_backend_manager.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_custom_identity_provider_mapper" "canvas_project_owners" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.canvas_project_owners_grp}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.canvas_project_owners_grp}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.canvas_project_owners_grp
      }
    ])
  }

  depends_on = [
    keycloak_group.canvas_project_owners
  ]
}

# =============================================================================
# New Groups for Granular Environment Access
# Format: <clientname>-<groupname>-<environment_name>
# Old groups are preserved. The same-name realm role is NOT assigned to new groups.
# =============================================================================

resource "keycloak_group" "canvas_project_owners_new" {
  realm_id = var.keycloak_realm_name
  name     = local.canvas_project_owners_new_grp
}

resource "keycloak_group_roles" "canvas_project_owners_new" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.canvas_project_owners_new.id
  role_ids = [
    keycloak_role.canvas_manager.id,
    keycloak_role.canvas_backend_manager.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_custom_identity_provider_mapper" "canvas_project_owners_new" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.canvas_project_owners_new_grp}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.canvas_project_owners_new_grp}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.canvas_project_owners_new_entra_claim
      }
    ])
  }

  depends_on = [keycloak_group.canvas_project_owners_new]
}

# =============================================================================
# Keycloak OIDC Public Client for Canvas
# =============================================================================

resource "keycloak_openid_client" "canvas" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id

  name        = "Canvas Application"
  description = "Public OIDC client for Canvas SPA"
  enabled     = true

  # Public client - no client secret (suitable for SPAs)
  access_type                  = "PUBLIC"
  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = true
  service_accounts_enabled     = false

  # Disable full scope, roles are assigned via keycloak_generic_role_mapper
  full_scope_allowed = false

  # PKCE is required for public clients
  pkce_code_challenge_method = var.pkce_code_challenge_method

  valid_redirect_uris = [
    "http://localhost:3000/auth/callback",
    "${local.canvas_external_url}/*",
    "${local.canvas_external_url}/auth/callback",
    "${local.canvas_external_url}/silent-renew",
    "${var.environment_base_url}/*"
  ]

  web_origins = [
    "http://localhost:3000",
    local.canvas_external_url,
    var.environment_base_url
  ]

  valid_post_logout_redirect_uris = [
    "http://localhost:3000/auth/logout",
    "${local.canvas_external_url}/*",
    "${var.environment_base_url}/*"
  ]

  login_theme = ""
}

# =============================================================================
# Protocol Mappers for Canvas Client
# =============================================================================

resource "keycloak_openid_user_realm_role_protocol_mapper" "canvas_realm_roles" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.canvas.id
  name      = "realm-roles"

  claim_name          = "roles"
  multivalued         = true
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_group_membership_protocol_mapper" "canvas_groups" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.canvas.id
  name      = "groups"

  claim_name          = "groups"
  full_path           = false
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "canvas_username" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.canvas.id
  name      = "username"

  user_attribute      = "username"
  claim_name          = "preferred_username"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "canvas_email" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.canvas.id
  name      = "email"

  user_attribute      = "email"
  claim_name          = "email"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

# =============================================================================
# Keycloak OIDC Confidential Client for Canvas Backend
# =============================================================================

resource "keycloak_openid_client" "canvas_backend" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id_backend

  name        = "Canvas Backend Application"
  description = "Confidential OIDC client for Canvas Backend"
  enabled     = true

  # Confidential client - has client secret
  access_type                  = "CONFIDENTIAL"
  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  service_accounts_enabled     = true

  # Enable Standard Token Exchange
  standard_token_exchange_enabled = true

  valid_redirect_uris = [
    "http://localhost:3000/auth/callback"
  ]
  web_origins         = []
}

# =============================================================================
# Client Roles for Canvas
# =============================================================================

resource "keycloak_role" "canvas_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.canvas.id
  name        = "manager"
  description = "Manager role for Canvas application"
}

resource "keycloak_role" "canvas_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.canvas.id
  name        = "viewer"
  description = "Viewer role for Canvas application"
}

# =============================================================================
# Client Roles for Canvas Backend
# =============================================================================

resource "keycloak_role" "canvas_backend_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.canvas_backend.id
  name        = "manager"
  description = "Manager role for Canvas Backend application"
}

resource "keycloak_role" "canvas_backend_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.canvas_backend.id
  name        = "viewer"
  description = "Viewer role for Canvas Backend application"
}

# =============================================================================
# Role Mappers - Add Canvas Backend roles to Canvas Web client scope
# =============================================================================

resource "keycloak_generic_role_mapper" "canvas_web_backend_manager" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.canvas.id
  role_id   = keycloak_role.canvas_backend_manager.id
}

resource "keycloak_generic_role_mapper" "canvas_web_backend_viewer" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.canvas.id
  role_id   = keycloak_role.canvas_backend_viewer.id
}

# =============================================================================
# Hardcoded Claim Mappers - Region
# =============================================================================

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "canvas_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.canvas.id
  name      = "region"

  claim_name       = "region"

  # TODO This is just a placeholder, we will need a variable(s) for it
  claim_value      = var.aws_region
  
  claim_value_type = "String"

  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = false
}

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "canvas_backend_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.canvas_backend.id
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
# SSM Parameters for Canvas
# =============================================================================

resource "aws_ssm_parameter" "canvas_client_id" {
  name        = "${local.ssm_prefix}/canvas/keycloak/client_id"
  type        = "String"
  value       = keycloak_openid_client.canvas.client_id
  description = "Keycloak client ID for canvas (public client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "canvas_backend_client_id" {
  name        = "${local.ssm_prefix}/canvas/keycloak/backend_client_id"
  type        = "String"
  value       = keycloak_openid_client.canvas_backend.client_id
  description = "Keycloak client ID for canvas backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "canvas_backend_client_secret" {
  name        = "${local.ssm_prefix}/canvas/keycloak/backend_client_secret"
  type        = "SecureString"
  value       = keycloak_openid_client.canvas_backend.client_secret
  description = "Keycloak client secret for canvas backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "canvas_keycloak_realm" {
  name        = "${local.ssm_prefix}/canvas/keycloak/realm"
  type        = "String"
  value       = var.keycloak_realm_name
  description = "Keycloak realm for canvas"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "canvas_keycloak_url" {
  name        = "${local.ssm_prefix}/canvas/keycloak/url"
  type        = "String"
  value       = var.keycloak_external_url
  description = "Keycloak URL for canvas"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "canvas_external_url" {
  count = local.canvas_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/canvas/external_url"
  type        = "String"
  value       = local.canvas_external_url
  description = "canvas external URL"

  tags = local.module_tags
}

# =============================================================================
# S3 Bucket: Builder Agent Artefacts
# =============================================================================

resource "aws_s3_bucket" "builder_agent_artefacts" {
  bucket = local.builder_agent_artifacts_bucket

  tags = merge(local.module_tags, {
    Name        = local.builder_agent_artifacts_bucket
    Description = "Canvas builder agent artefacts storage"
  })
}

resource "aws_s3_bucket_versioning" "builder_agent_artefacts" {
  bucket = aws_s3_bucket.builder_agent_artefacts.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "builder_agent_artefacts" {
  bucket = aws_s3_bucket.builder_agent_artefacts.id

  rule {
    id     = "builder-agent-artifacts-lifecycle"
    status = "Enabled"

    # Empty filter applies to all objects in the bucket
    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "builder_agent_artefacts" {
  bucket = aws_s3_bucket.builder_agent_artefacts.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "builder_agent_artefacts" {
  bucket = aws_s3_bucket.builder_agent_artefacts.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_ssm_parameter" "canvas_builder_agent_artifacts_bucket" {
  name        = "${local.ssm_prefix}/canvas/builder_agent_artifacts_bucket"
  type        = "String"
  value       = aws_s3_bucket.builder_agent_artefacts.bucket
  description = "S3 bucket name for Canvas builder agent artefacts"

  tags = local.module_tags
}
