# =============================================================================
# SSM Parameter Store - Write Outputs for Downstream Pipelines
# =============================================================================
# This file writes Keycloak configuration to SSM for consumption by:
# - Application deployments (e.g., Temporal, OPA)
# - ConfigMap generation pipelines
# - Services using the keycloak/keycloak OpenTofu provider
# =============================================================================

# -----------------------------------------------------------------------------
# Keycloak Service Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "keycloak_namespace" {
  name        = "${local.ssm_prefix}/keycloak/namespace"
  type        = "String"
  value       = kubernetes_namespace.keycloak.metadata[0].name
  description = "Kubernetes namespace where Keycloak is deployed"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_endpoint" {
  name        = "${local.ssm_prefix}/keycloak/endpoint"
  type        = "String"
  value       = "keycloak.${kubernetes_namespace.keycloak.metadata[0].name}.svc.cluster.local:${var.keycloak_service_port}"
  description = "Keycloak internal service endpoint"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_host" {
  name        = "${local.ssm_prefix}/keycloak/host"
  type        = "String"
  value       = "keycloak.${kubernetes_namespace.keycloak.metadata[0].name}.svc.cluster.local"
  description = "Keycloak internal service host"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_port" {
  name        = "${local.ssm_prefix}/keycloak/port"
  type        = "String"
  value       = tostring(var.keycloak_service_port)
  description = "Keycloak service port"

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Keycloak External URL (for keycloak/keycloak provider in downstream pipelines)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "keycloak_external_url" {
  count = local.keycloak_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/external_url"
  type        = "String"
  value       = local.keycloak_external_url
  description = "Keycloak external URL for provider authentication"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_realm_url" {
  count = local.keycloak_realm_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/realm_url"
  type        = "String"
  value       = local.keycloak_realm_url
  description = "Keycloak realm URL for OIDC configuration"

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# ALB Integration Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "keycloak_target_group_arn" {
  count = var.enable_alb_integration ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/target_group_arn"
  type        = "String"
  value       = aws_lb_target_group.keycloak[0].arn
  description = "ARN of Keycloak ALB target group"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_listener_rule_arn" {
  count = var.enable_alb_integration ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/listener_rule_arn"
  type        = "String"
  value       = aws_lb_listener_rule.keycloak[0].arn
  description = "ARN of Keycloak ALB listener rule"

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Keycloak Configuration Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "keycloak_admin_user" {
  name        = "${local.ssm_prefix}/keycloak/admin_user"
  type        = "SecureString"
  value       = var.keycloak_admin_user
  description = "Keycloak admin username"

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# OIDC Identity Provider Outputs (optional)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "keycloak_oidc_alias" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/alias"
  type        = "String"
  value       = var.oidc_identity_provider_alias
  description = "Alias for the external OIDC identity provider"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_display_name" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/display_name"
  type        = "String"
  value       = var.oidc_identity_provider_display_name
  description = "Display name for the external OIDC identity provider"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_enabled" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/enabled"
  type        = "String"
  value       = tostring(var.oidc_identity_provider_enabled)
  description = "Whether login via external OIDC identity provider is enabled"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_authorization_url" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/authorization_url"
  type        = "String"
  value       = var.oidc_identity_provider_authorization_url
  description = "Authorization endpoint URL for the external OIDC identity provider"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_token_url" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/token_url"
  type        = "String"
  value       = var.oidc_identity_provider_token_url
  description = "Token endpoint URL for the external OIDC identity provider"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_user_info_url" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/user_info_url"
  type        = "String"
  value       = var.oidc_identity_provider_user_info_url
  description = "UserInfo endpoint URL for the external OIDC identity provider"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_jwks_url" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/jwks_url"
  type        = "String"
  value       = var.oidc_identity_provider_jwks_url
  description = "JWKS endpoint URL for the external OIDC identity provider"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_issuer" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/issuer"
  type        = "String"
  value       = var.oidc_identity_provider_issuer
  description = "Issuer URL used to validate tokens from the external OIDC identity provider"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_logout_url" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/logout_url"
  type        = "String"
  value       = var.oidc_identity_provider_logout_url
  description = "End-session logout endpoint URL for the external OIDC identity provider"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_client_id" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/client_id"
  type        = "String"
  value       = var.oidc_identity_provider_client_id
  description = "Client ID for the external OIDC identity provider"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_client_secret" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/client_secret"
  type        = "SecureString"
  value       = var.oidc_identity_provider_client_secret
  description = "Client secret for the external OIDC identity provider"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_default_scopes" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/default_scopes"
  type        = "String"
  value       = var.oidc_identity_provider_default_scopes
  description = "Default scopes requested from the external OIDC identity provider"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_sync_mode" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/sync_mode"
  type        = "String"
  value       = var.oidc_identity_provider_sync_mode
  description = "User sync mode for brokered users from external OIDC identity provider"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_hide_on_login_page" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/hide_on_login_page"
  type        = "String"
  value       = tostring(var.oidc_identity_provider_hide_on_login_page)
  description = "Whether to hide external OIDC identity provider on login page"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_client_auth_method" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/client_auth_method"
  type        = "String"
  value       = var.oidc_identity_provider_client_auth_method
  description = "Client authentication method for external OIDC identity provider"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_enable_role_mappers" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/enable_role_mappers"
  type        = "String"
  value       = tostring(var.oidc_identity_provider_enable_role_mappers)
  description = "Whether OIDC claim-to-role mappers are enabled"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_enable_group_mappers" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/enable_group_mappers"
  type        = "String"
  value       = tostring(var.oidc_identity_provider_enable_group_mappers)
  description = "Whether OIDC claim-to-group mappers are enabled"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_roles_claim_name" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/roles_claim_name"
  type        = "String"
  value       = var.oidc_identity_provider_roles_claim_name
  description = "OIDC claim name used for role mapping"

  tags = local.common_tags
}

resource "aws_ssm_parameter" "keycloak_oidc_groups_claim_name" {
  count       = var.enable_oidc_identity_provider ? 1 : 0

  name        = "${local.ssm_prefix}/keycloak/idp/groups_claim_name"
  type        = "String"
  value       = var.oidc_identity_provider_groups_claim_name
  description = "OIDC claim name used for group mapping"

  tags = local.common_tags
}