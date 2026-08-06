# =============================================================================
# Integration Hub Submodule - Main Configuration
# =============================================================================
# This submodule creates the Keycloak OIDC client and related configuration
# for the Integration Hub application.
# =============================================================================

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

data "keycloak_openid_client" "secgov_backend_core" {
  realm_id  = var.keycloak_realm_name
  client_id = "sec-gov-control-plane-backend-core"
}

data "keycloak_role" "hub_opa_manager" {
  realm_id  = var.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core.id
  name      = "hub-opa-manager"
}

# authorized_idp role lookup (temporary)
data "keycloak_role" "authorized_idp" {
  count    = var.enable_granular_env_access ? 1 : 0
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

  # New group names for RIAI-9167 (granular env access, no realm role, no authorized_idp)
  integration_hub_admin_new_group    = "integration_hub-ih_admin"
  integration_hub_executor_new_group = "integration_hub-ih_executor"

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
  role_ids = compact([
    keycloak_role.integration_hub_admin.id,
    keycloak_role.integration_hub_manager.id,
    keycloak_role.integration_hub_backend_manager.id,
    data.keycloak_role.hub_opa_manager.id,
    data.keycloak_role.broker_read_token.id,
    var.enable_granular_env_access ? data.keycloak_role.authorized_idp[0].id : null,
  ])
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
  role_ids = compact([
    keycloak_role.integration_hub_executor.id,
    keycloak_role.integration_hub_viewer.id,
    keycloak_role.integration_hub_backend_viewer.id,
    data.keycloak_role.broker_read_token.id,
    var.enable_granular_env_access ? data.keycloak_role.authorized_idp[0].id : null,
  ])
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
# New Groups for Granular Environment Access (RIAI-9167)
# Format: <product>-<groupname>
# Old groups are preserved. Realm roles are NOT assigned to new groups.
# =============================================================================

resource "keycloak_group" "integration_hub_admin_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  name     = local.integration_hub_admin_new_group
}

resource "keycloak_group_roles" "integration_hub_admin_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.integration_hub_admin_new[0].id
  role_ids = [
    keycloak_role.integration_hub_manager.id,
    keycloak_role.integration_hub_backend_manager.id,
    data.keycloak_role.broker_read_token.id,
  ]
}

resource "keycloak_group" "integration_hub_executor_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  name     = local.integration_hub_executor_new_group
}

resource "keycloak_group_roles" "integration_hub_executor_new" {
  count    = var.keycloak_default_group_mode == "restricted" && var.enable_granular_env_access ? 1 : 0
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.integration_hub_executor_new[0].id
  role_ids = [
    keycloak_role.integration_hub_viewer.id,
    keycloak_role.integration_hub_backend_viewer.id,
    data.keycloak_role.broker_read_token.id,
  ]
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

# =============================================================================
# IRSA: IAM Role for Integration Hub Forward-Engineering Agents
# =============================================================================
# IAM role assumed via IRSA by the forward-engineering agent pods
# (ServiceAccount "${var.ih_agents_forward_eng_service_account_name}" in the
# "${var.ih_agents_forward_eng_namespace}" namespace). Grants Bedrock model
# invocation, S3 artifact access, Lambda deployment, scoped IAM PassRole for the
# shared lambdaExecutionRole, and CloudWatch Logs.
#
# Reuses the ih-agents locals for account id, artifacts bucket, tags, and SSM
# prefix. Gated by var.enable_ih_agents.
# =============================================================================

resource "aws_iam_role" "ih_agents_forward_eng" {
  count = var.enable_ih_agents ? 1 : 0

  name = "${var.environment_name}-integration-hub-forward-eng-agents-irsa"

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
            "${local.oidc_issuer_id}:aud" = "sts.amazonaws.com"
            "${local.oidc_issuer_id}:sub" = "system:serviceaccount:${var.ih_agents_forward_eng_namespace}:${var.ih_agents_forward_eng_service_account_name}"
          }
        }
      }
    ]
  })

  tags = merge(local.ih_agents_tags, {
    Name = "${var.environment_name}-integration-hub-forward-eng-agents-irsa"
  })
}

# =============================================================================
# IAM Policy: Forward-Engineering Agents Permissions
# =============================================================================

data "aws_iam_policy_document" "ih_agents_forward_eng" {
  count = var.enable_ih_agents ? 1 : 0

  statement {
    sid    = "BedrockInvokeApprovedModels"
    effect = "Allow"
    actions = [
      "bedrock:InvokeModel",
      "bedrock:InvokeModelWithResponseStream"
    ]
    resources = [
      "arn:aws:bedrock:${var.aws_region}::foundation-model/amazon.titan-embed-text-v2:0",
      "arn:aws:bedrock:*::foundation-model/anthropic.claude-sonnet-4-5-20250929-v1:0",
      "arn:aws:bedrock:*::foundation-model/anthropic.claude-opus-4-5-20251101-v1:0",
      "arn:aws:bedrock:${var.aws_region}:${local.ih_agents_account_id}:inference-profile/us.anthropic.claude-sonnet-4-5-20250929-v1:0",
      "arn:aws:bedrock:${var.aws_region}:${local.ih_agents_account_id}:inference-profile/global.anthropic.claude-sonnet-4-5-20250929-v1:0",
      "arn:aws:bedrock:${var.aws_region}:${local.ih_agents_account_id}:inference-profile/us.anthropic.claude-opus-4-5-20251101-v1:0"
    ]
  }

  statement {
    sid    = "S3ArtifactsBucketAccess"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
      "s3:DeleteObject"
    ]
    resources = [
      "arn:aws:s3:::${local.ih_agents_artifacts_bucket}/*"
    ]
  }

  statement {
    sid    = "S3ArtifactsBucketList"
    effect = "Allow"
    actions = [
      "s3:ListBucket"
    ]
    resources = [
      "arn:aws:s3:::${local.ih_agents_artifacts_bucket}"
    ]
  }

  statement {
    sid    = "LambdaManageAppFunctions"
    effect = "Allow"
    actions = [
      "lambda:CreateFunction",
      "lambda:UpdateFunctionCode",
      "lambda:UpdateFunctionConfiguration",
      "lambda:GetFunction",
      "lambda:GetFunctionConfiguration",
      "lambda:PublishVersion",
      "lambda:ListVersionsByFunction",
      "lambda:GetFunctionUrlConfig",
      "lambda:CreateFunctionUrlConfig",
      "lambda:UpdateFunctionUrlConfig",
      "lambda:DeleteFunctionUrlConfig",
      "lambda:AddPermission",
      "lambda:RemovePermission",
      "lambda:GetPolicy"
    ]
    resources = [
      "arn:aws:lambda:${var.aws_region}:${local.ih_agents_account_id}:function:agent-deployed-app"
    ]
  }

  statement {
    sid    = "IAMReadAndPassExecutionRole"
    effect = "Allow"
    actions = [
      "iam:GetRole",
      "iam:PassRole"
    ]
    resources = [
      "arn:aws:iam::${local.ih_agents_account_id}:role/lambdaExecutionRole"
    ]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["lambda.amazonaws.com"]
    }
  }

  statement {
    sid    = "IAMCreateAndManagePrefixedRoles"
    effect = "Allow"
    actions = [
      "iam:CreateRole",
      "iam:AttachRolePolicy",
      "iam:PutRolePolicy"
    ]
    resources = [
      "arn:aws:iam::${local.ih_agents_account_id}:role/ih-agent-*"
    ]
  }

  statement {
    sid    = "CloudWatchLogsForAppFunctions"
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogGroups"
    ]
    resources = [
      "arn:aws:logs:${var.aws_region}:${local.ih_agents_account_id}:log-group:/ecs/${var.environment_name}-ih-agents*"
    ]
  }
}

resource "aws_iam_policy" "ih_agents_forward_eng" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${var.environment_name}-integration-hub-forward-eng-agents-irsaPolicy"
  description = "Permissions for Integration Hub forward-engineering agents: Bedrock invoke, S3 artifacts, Lambda deployment, scoped IAM, and CloudWatch Logs"
  policy      = data.aws_iam_policy_document.ih_agents_forward_eng[0].json

  tags = merge(local.ih_agents_tags, {
    Name = "${var.environment_name}-integration-hub-forward-eng-agents-irsaPolicy"
  })
}

resource "aws_iam_role_policy_attachment" "ih_agents_forward_eng" {
  count = var.enable_ih_agents ? 1 : 0

  role       = aws_iam_role.ih_agents_forward_eng[0].name
  policy_arn = aws_iam_policy.ih_agents_forward_eng[0].arn
}

# =============================================================================
# SSM Parameter: Forward-Engineering Agents IRSA Role ARN
# =============================================================================

resource "aws_ssm_parameter" "ih_agents_forward_eng_irsa_role_arn" {
  count = var.enable_ih_agents ? 1 : 0

  name        = "${local.ih_agents_ssm_prefix}/irsa_role_arn"
  type        = "String"
  value       = aws_iam_role.ih_agents_forward_eng[0].arn
  description = "IAM role ARN for Integration Hub forward-engineering agents IRSA — annotate ServiceAccount ${var.ih_agents_forward_eng_service_account_name} in namespace ${var.ih_agents_forward_eng_namespace}"
  overwrite   = true

  tags = local.ih_agents_tags
}
