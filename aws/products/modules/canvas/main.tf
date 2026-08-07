# =============================================================================
# Canvas Submodule - Main Configuration
# =============================================================================
# This submodule creates the Keycloak OIDC client and related configuration
# for the Canvas application.
# =============================================================================

# Required providers are declared in versions.tf

# =============================================================================
# Local Values
# =============================================================================

# authorized_idp role lookup (temporary)
data "keycloak_role" "authorized_idp" {
  count    = var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  name     = local.authorized_idp_role_name
}

data "keycloak_openid_client" "secgov_backend_core" {
  realm_id  = var.keycloak_realm_name
  client_id = "sec-gov-control-plane-backend-core"
}

data "keycloak_role" "canvas_opa_manager" {
  realm_id  = var.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core.id
  name      = "canvas-opa-manager"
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

  # New group names for RIAI-9167 (granular env access, no realm role, no authorized_idp)
  canvas_project_owners_new_grp = "canvas-project_owner"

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
  role_ids = compact([
    keycloak_role.canvas_project_owner.id,
    keycloak_role.canvas_manager.id,
    keycloak_role.canvas_backend_manager.id,
    data.keycloak_role.canvas_opa_manager.id,
    var.enable_granular_env_access ? data.keycloak_role.authorized_idp[0].id : null,
  ])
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
# New Groups for Granular Environment Access (RIAI-9167)
# Format: <product>-<groupname>
# Old groups are preserved. Realm roles are NOT assigned to new groups.
# =============================================================================

resource "keycloak_group" "canvas_project_owners_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  name     = local.canvas_project_owners_new_grp
}

resource "keycloak_group_roles" "canvas_project_owners_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.canvas_project_owners_new[0].id
  role_ids = [
    keycloak_role.canvas_manager.id,
    keycloak_role.canvas_backend_manager.id,
    data.keycloak_role.canvas_opa_manager.id,
  ]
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

  # Enable full scope so all realm roles appear in the Scope tab
  full_scope_allowed = true

  valid_redirect_uris = [
    "http://localhost:3000/auth/callback"
  ]
  web_origins = []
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

  claim_name = "region"

  # TODO This is just a placeholder, we will need a variable(s) for it
  claim_value = var.aws_region

  claim_value_type = "String"

  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = false
}

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "canvas_backend_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.canvas_backend.id
  name      = "region"

  claim_name = "region"

  # TODO This is just a placeholder, we will need a variable(s) for it
  claim_value = var.aws_region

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

# =============================================================================
# Canvas Agent Substrates
# =============================================================================

# Canvas agents need to be launchable either in 'untrusted' or 'trusted' mode.
# This is achieved by a combination of provisioning constraints and (dubiously) cluster assignment.
# The 'substrate' refers to environment-scoped and trust-level dependent resources 
# that are required in those clusters to support this - secrets, fargate, profiles, namespaces, network policies, etc.
# We thus have two substrates (untrusted - aka sandbox, and trusted - aka production) 
# but only instantiate one at a time here to avoid
# trying to do kubectl provider swapping in the same run - a possibility as
# the sandbox and production clusters could be different clusters, rather than the 'environment' cluster.
# In summary: you have to run the workflow twice to provision both substrates.
# That said this setup gives us complete flexibility in the cluster config,
# which is especially important given that here has been no firm decision yet on that...



module "agent_substrate" {
  source = "./agent-substrate"
  count  = var.enable_agent_substrate ? 1 : 0

  environment_name       = var.environment_name
  trust_level             = var.trust_level
  agent_cluster_name     = var.agent_cluster_name
  enable_agent_tavily    = var.enable_agent_tavily
  agent_parallel_api_key = var.agent_parallel_api_key
  ssm_prefix             = local.ssm_prefix
  tags                   = local.module_tags
}