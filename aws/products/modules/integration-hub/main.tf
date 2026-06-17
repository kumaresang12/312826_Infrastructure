# =============================================================================
# Integration Hub Submodule - Main Configuration
# =============================================================================
# This submodule creates the Keycloak OIDC client and related configuration
# for the Integration Hub application.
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
# Data Sources - Broker Client
# =============================================================================

data "keycloak_openid_client" "broker" {
  realm_id  = var.keycloak_realm_name
  client_id = "broker"
}

data "keycloak_role" "broker_read_token" {
  realm_id  = var.keycloak_realm_name
  client_id = data.keycloak_openid_client.broker.id
  name      = "read-token"
}

# authorized_accenture_eso role lookup (temporary)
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

  # Integration Hub external URL
  integration_hub_external_url = var.environment_base_url != "" ? "${var.environment_base_url}${var.integration_hub_path}" : ""
  # Integration Hub Keycloak role/group names
  integration_hub_admin_role     = "${var.keycloak_name_prefix}-integration_hub-${var.keycloak_name_env_code}-ih_admin"
  integration_hub_admin_group    = "${var.keycloak_name_prefix}-integration_hub-${var.keycloak_name_env_code}-ih_admin"
  integration_hub_executor_role  = "${var.keycloak_name_prefix}-integration_hub-${var.keycloak_name_env_code}-ih_executor"
  integration_hub_executor_group = "${var.keycloak_name_prefix}-integration_hub-${var.keycloak_name_env_code}-ih_executor"

  # New groups: <clientname>-<groupname> (no env suffix)
  # Entra Roles claim value: <clientname>-<groupname>-<environment_name>
  integration_hub_admin_new_group          = "integration_hub-ih_admin"
  integration_hub_admin_new_entra_claim    = "integration_hub-ih_admin-${var.environment_name}"
  integration_hub_executor_new_group       = "integration_hub-ih_executor"
  integration_hub_executor_new_entra_claim = "integration_hub-ih_executor-${var.environment_name}"

  # Module-specific tags
  module_tags = merge(var.tags, {
    Application = "integration_hub"
  })

  # S3 bucket name (created by canvas-ide module)
  vscode_uploads_bucket = "riai-${var.environment_name}-vscode-uploads"
}

# =============================================================================
# Data Sources - EKS OIDC Provider
# =============================================================================

data "aws_ssm_parameter" "eks_oidc_provider_arn" {
  name = "${local.ssm_prefix}/eks/oidc_provider_arn"
}

data "aws_ssm_parameter" "eks_oidc_provider_url" {
  name = "${local.ssm_prefix}/eks/oidc_provider_url"
}

locals {
  eks_oidc_provider_arn = data.aws_ssm_parameter.eks_oidc_provider_arn.value
  eks_oidc_provider_url = data.aws_ssm_parameter.eks_oidc_provider_url.value
  oidc_issuer_id        = replace(local.eks_oidc_provider_url, "https://", "")
}

resource "keycloak_role" "integration_hub_admin" {
  realm_id    = var.keycloak_realm_name
  name        = local.integration_hub_admin_role
  description = "Realm role for Integration Hub admins"
}

resource "keycloak_group" "integration_hub_admin" {
  realm_id = var.keycloak_realm_name
  name     = local.integration_hub_admin_group
}

resource "keycloak_group_roles" "integration_hub_admin" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.integration_hub_admin.id
  role_ids = [
    keycloak_role.integration_hub_admin.id,
    keycloak_role.integration_hub_manager.id,
    keycloak_role.integration_hub_backend_manager.id,
    data.keycloak_role.broker_read_token.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_role" "integration_hub_executor" {
  realm_id    = var.keycloak_realm_name
  name        = local.integration_hub_executor_role
  description = "Realm role for Integration Hub executors"
}

resource "keycloak_group" "integration_hub_executor" {
  realm_id = var.keycloak_realm_name
  name     = local.integration_hub_executor_group
}

resource "keycloak_group_roles" "integration_hub_executor" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.integration_hub_executor.id
  role_ids = [
    keycloak_role.integration_hub_executor.id,
    keycloak_role.integration_hub_viewer.id,
    keycloak_role.integration_hub_backend_viewer.id,
    data.keycloak_role.broker_read_token.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_custom_identity_provider_mapper" "integration_hub_admin" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.integration_hub_admin_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.integration_hub_admin_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.integration_hub_admin_group
      }
    ])
  }

  depends_on = [
    keycloak_group.integration_hub_admin
  ]
}

resource "keycloak_custom_identity_provider_mapper" "integration_hub_executor" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.integration_hub_executor_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.integration_hub_executor_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.integration_hub_executor_group
      }
    ])
  }

  depends_on = [
    keycloak_group.integration_hub_executor
  ]
}

# =============================================================================
# New Groups for Granular Environment Access
# Format: <clientname>-<groupname>-<environment_name>
# Old groups are preserved. The same-name realm role is NOT assigned to new groups.
# =============================================================================

resource "keycloak_group" "integration_hub_admin_new" {
  realm_id = var.keycloak_realm_name
  name     = local.integration_hub_admin_new_group
}

resource "keycloak_group_roles" "integration_hub_admin_new" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.integration_hub_admin_new.id
  role_ids = [
    keycloak_role.integration_hub_manager.id,
    keycloak_role.integration_hub_backend_manager.id,
    data.keycloak_role.broker_read_token.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_custom_identity_provider_mapper" "integration_hub_admin_new" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.integration_hub_admin_new_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.integration_hub_admin_new_group}"
    claims = jsonencode([{ key = "roles", value = local.integration_hub_admin_new_entra_claim }])
  }

  depends_on = [keycloak_group.integration_hub_admin_new]
}

resource "keycloak_group" "integration_hub_executor_new" {
  realm_id = var.keycloak_realm_name
  name     = local.integration_hub_executor_new_group
}

resource "keycloak_group_roles" "integration_hub_executor_new" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.integration_hub_executor_new.id
  role_ids = [
    keycloak_role.integration_hub_viewer.id,
    keycloak_role.integration_hub_backend_viewer.id,
    data.keycloak_role.broker_read_token.id,
    data.keycloak_role.authorized_accenture_eso.id,
  ]
}

resource "keycloak_custom_identity_provider_mapper" "integration_hub_executor_new" {
  count                    = var.enable_oidc_role_mappers ? 1 : 0
  realm                    = var.keycloak_realm_name
  name                     = "${local.integration_hub_executor_new_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.integration_hub_executor_new_group}"
    claims = jsonencode([{ key = "roles", value = local.integration_hub_executor_new_entra_claim }])
  }

  depends_on = [keycloak_group.integration_hub_executor_new]
}

# =============================================================================
# Keycloak OIDC Public Client for Integration Hub
# =============================================================================

resource "keycloak_openid_client" "integration_hub" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id

  name        = "Integration Hub Application"
  description = "Public OIDC client for Integration Hub SPA"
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
  pkce_code_challenge_method = ""

  valid_redirect_uris = [
    "http://localhost:3000/auth/callback",
    "${local.integration_hub_external_url}/*",
    "${local.integration_hub_external_url}/auth/callback",
    "${local.integration_hub_external_url}/silent-renew",
    "${var.environment_base_url}/*"
  ]

  web_origins = [
    "http://localhost:3000",
    local.integration_hub_external_url,
    var.environment_base_url
  ]

  valid_post_logout_redirect_uris = [
    "http://localhost:3000/auth/logout",
    "${local.integration_hub_external_url}/*",
    "${var.environment_base_url}/*"
  ]

  login_theme = ""
}

# =============================================================================
# Protocol Mappers for Integration Hub Client
# =============================================================================

resource "keycloak_openid_user_realm_role_protocol_mapper" "integration_hub_realm_roles" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.integration_hub.id
  name      = "realm-roles"

  claim_name          = "roles"
  multivalued         = true
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_group_membership_protocol_mapper" "integration_hub_groups" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.integration_hub.id
  name      = "groups"

  claim_name          = "groups"
  full_path           = false
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "integration_hub_username" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.integration_hub.id
  name      = "username"

  user_attribute      = "username"
  claim_name          = "preferred_username"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

resource "keycloak_openid_user_attribute_protocol_mapper" "integration_hub_email" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.integration_hub.id
  name      = "email"

  user_attribute      = "email"
  claim_name          = "email"
  claim_value_type    = "String"
  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = true
}

# =============================================================================
# Keycloak OIDC Confidential Client for Integration Hub Backend
# =============================================================================

resource "keycloak_openid_client" "integration_hub_backend" {
  realm_id  = var.keycloak_realm_name
  client_id = var.keycloak_client_id_backend

  name        = "Integration Hub Backend Application"
  description = "Confidential OIDC client for Integration Hub Backend"
  enabled     = true

  # Confidential client - has client secret
  access_type                  = "CONFIDENTIAL"
  standard_flow_enabled        = false
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  service_accounts_enabled     = true

  # Enable Standard Token Exchange
  standard_token_exchange_enabled = true

  # Disable full scope; roles are explicitly mapped via keycloak_generic_role_mapper
  full_scope_allowed = false

  valid_redirect_uris = []
  web_origins         = []
}

# =============================================================================
# Client Roles for Integration Hub
# =============================================================================

resource "keycloak_role" "integration_hub_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.integration_hub.id
  name        = "manager"
  description = "Manager role for Integration Hub application"
}

resource "keycloak_role" "integration_hub_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.integration_hub.id
  name        = "viewer"
  description = "Viewer role for Integration Hub application"
}

# =============================================================================
# Client Roles for Integration Hub Backend
# =============================================================================

resource "keycloak_role" "integration_hub_backend_manager" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.integration_hub_backend.id
  name        = "manager"
  description = "Manager role for Integration Hub Backend application"
}

resource "keycloak_role" "integration_hub_backend_viewer" {
  realm_id    = var.keycloak_realm_name
  client_id   = keycloak_openid_client.integration_hub_backend.id
  name        = "viewer"
  description = "Viewer role for Integration Hub Backend application"
}

# =============================================================================
# Role Mappers - Add Integration Hub Backend roles to Integration Hub Web client scope
# =============================================================================

resource "keycloak_generic_role_mapper" "integration_hub_web_backend_manager" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.integration_hub.id
  role_id   = keycloak_role.integration_hub_backend_manager.id
}

resource "keycloak_generic_role_mapper" "integration_hub_web_backend_viewer" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.integration_hub.id
  role_id   = keycloak_role.integration_hub_backend_viewer.id
}

# Add broker read-token role to the integration-hub-backend-core client scope
resource "keycloak_generic_role_mapper" "integration_hub_backend_broker_read_token" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.integration_hub_backend.id
  role_id   = data.keycloak_role.broker_read_token.id
}

# =============================================================================
# Hardcoded Claim Mappers - Region
# =============================================================================

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "integration_hub_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.integration_hub.id
  name      = "region"

  claim_name = "region"

  # TODO This is just a placeholder, we will need a variable(s) for it
  claim_value = var.aws_region

  claim_value_type = "String"

  add_to_id_token     = true
  add_to_access_token = true
  add_to_userinfo     = false
}

resource "keycloak_openid_hardcoded_claim_protocol_mapper" "integration_hub_backend_region" {
  realm_id  = var.keycloak_realm_name
  client_id = keycloak_openid_client.integration_hub_backend.id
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
# SSM Parameters for Integration Hub
# =============================================================================

resource "aws_ssm_parameter" "integration_hub_client_id" {
  name        = "${local.ssm_prefix}/integration_hub/keycloak/client_id"
  type        = "String"
  value       = keycloak_openid_client.integration_hub.client_id
  description = "Keycloak client ID for integration_hub (public client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "integration_hub_backend_client_id" {
  name        = "${local.ssm_prefix}/integration_hub/keycloak/backend_client_id"
  type        = "String"
  value       = keycloak_openid_client.integration_hub_backend.client_id
  description = "Keycloak client ID for integration_hub backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "integration_hub_backend_client_secret" {
  name        = "${local.ssm_prefix}/integration_hub/keycloak/backend_client_secret"
  type        = "SecureString"
  value       = keycloak_openid_client.integration_hub_backend.client_secret
  description = "Keycloak client secret for integration_hub backend (confidential client)"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "integration_hub_keycloak_realm" {
  name        = "${local.ssm_prefix}/integration_hub/keycloak/realm"
  type        = "String"
  value       = var.keycloak_realm_name
  description = "Keycloak realm for integration_hub"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "integration_hub_keycloak_url" {
  name        = "${local.ssm_prefix}/integration_hub/keycloak/url"
  type        = "String"
  value       = var.keycloak_external_url
  description = "Keycloak URL for integration_hub"

  tags = local.module_tags
}

resource "aws_ssm_parameter" "integration_hub_external_url" {
  count = local.integration_hub_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/integration_hub/external_url"
  type        = "String"
  value       = local.integration_hub_external_url
  description = "integration_hub external URL"

  tags = local.module_tags
}

# =============================================================================
# IRSA: IAM Role for Integration Hub Service Account
# =============================================================================

resource "aws_iam_role" "integration_hub" {
  name = "${var.environment_name}-integration-hub-irsa"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = local.eks_oidc_provider_arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${local.oidc_issuer_id}:sub" = "system:serviceaccount:${var.integration_hub_namespace}:${var.integration_hub_service_account_name}"
            "${local.oidc_issuer_id}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-integration-hub-irsa"
  })
}

# =============================================================================
# IAM Policy: S3 Access for VSCode Uploads
# =============================================================================

data "aws_iam_policy_document" "vscode_uploads" {
  statement {
    sid    = "VSCodeUploadsReadWrite"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
      "s3:DeleteObject"
    ]
    resources = [
      "arn:aws:s3:::${local.vscode_uploads_bucket}/*"
    ]
  }

  statement {
    sid    = "VSCodeUploadsListBucket"
    effect = "Allow"
    actions = [
      "s3:ListBucket"
    ]
    resources = [
      "arn:aws:s3:::${local.vscode_uploads_bucket}"
    ]
  }
}

resource "aws_iam_policy" "vscode_uploads" {
  name        = "${var.environment_name}-integration-hub-vscode-uploads"
  description = "Allow Integration Hub pods to read/write to the VSCode uploads bucket"
  policy      = data.aws_iam_policy_document.vscode_uploads.json

  tags = merge(local.module_tags, {
    Name = "${var.environment_name}-integration-hub-vscode-uploads"
  })
}

resource "aws_iam_role_policy_attachment" "vscode_uploads" {
  role       = aws_iam_role.integration_hub.name
  policy_arn = aws_iam_policy.vscode_uploads.arn
}

# =============================================================================
# SSM Parameter: IRSA Role ARN
# =============================================================================

resource "aws_ssm_parameter" "irsa_role_arn" {
  name        = "${local.ssm_prefix}/integration_hub/irsa/role_arn"
  type        = "String"
  value       = aws_iam_role.integration_hub.arn
  description = "IAM role ARN for Integration Hub IRSA"

  tags = local.module_tags
}
