# =============================================================================
# Tools Component - Keycloak Realm Roles, Groups and Identity Provider Mappers
# =============================================================================

locals {
  tools_admin_role     = "${var.keycloak_name_prefix}-tools-${var.keycloak_name_env_code}-tools_admin"
  tools_admin_group    = "${var.keycloak_name_prefix}-tools-${var.keycloak_name_env_code}-tools_admin"
  tools_executor_role  = "${var.keycloak_name_prefix}-tools-${var.keycloak_name_env_code}-tools_executor"
  tools_executor_group = "${var.keycloak_name_prefix}-tools-${var.keycloak_name_env_code}-tools_executor"
}

resource "keycloak_role" "tools_admin" {
  realm_id    = var.keycloak_realm_name
  name        = local.tools_admin_role
  description = "Realm role for Tools admins"
}

resource "keycloak_group" "tools_admin" {
  realm_id = var.keycloak_realm_name
  name     = local.tools_admin_group
}

resource "keycloak_group_roles" "tools_admin" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.tools_admin.id
  role_ids = [
    keycloak_role.tools_admin.id
  ]
}

resource "keycloak_attribute_to_role_identity_provider_mapper" "tools_admin" {
  realm                   = var.keycloak_realm_name
  name                    = "${local.tools_admin_role}-role-mapper"
  identity_provider_alias = var.oidc_identity_provider_alias
  role                    = local.tools_admin_role
  claim_name              = "roles"
  claim_value             = local.tools_admin_role

  extra_config = {
    syncMode = var.oidc_identity_provider_mapper_sync_mode
  }

  depends_on = [
    keycloak_role.tools_admin
  ]
}

resource "keycloak_custom_identity_provider_mapper" "tools_admin" {
  realm                    = var.keycloak_realm_name
  name                     = "${local.tools_admin_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.tools_admin_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.tools_admin_group
      }
    ])
  }

  depends_on = [
    keycloak_group.tools_admin
  ]
}

resource "keycloak_role" "tools_executor" {
  realm_id    = var.keycloak_realm_name
  name        = local.tools_executor_role
  description = "Realm role for Tools executors"
}

resource "keycloak_group" "tools_executor" {
  realm_id = var.keycloak_realm_name
  name     = local.tools_executor_group
}

resource "keycloak_group_roles" "tools_executor" {
  realm_id = var.keycloak_realm_name
  group_id = keycloak_group.tools_executor.id
  role_ids = [
    keycloak_role.tools_executor.id
  ]
}

resource "keycloak_attribute_to_role_identity_provider_mapper" "tools_executor" {
  realm                   = var.keycloak_realm_name
  name                    = "${local.tools_executor_role}-role-mapper"
  identity_provider_alias = var.oidc_identity_provider_alias
  role                    = local.tools_executor_role
  claim_name              = "roles"
  claim_value             = local.tools_executor_role

  extra_config = {
    syncMode = var.oidc_identity_provider_mapper_sync_mode
  }

  depends_on = [
    keycloak_role.tools_executor
  ]
}

resource "keycloak_custom_identity_provider_mapper" "tools_executor" {
  realm                    = var.keycloak_realm_name
  name                     = "${local.tools_executor_group}-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = var.oidc_identity_provider_mapper_sync_mode
    "are.claim.values.regex" = "false"
    group                    = "/${local.tools_executor_group}"
    claims = jsonencode([
      {
        key   = "roles"
        value = local.tools_executor_group
      }
    ])
  }

  depends_on = [
    keycloak_group.tools_executor
  ]
}
