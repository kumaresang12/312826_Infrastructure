# =============================================================================
# IAM Groups and Identity Provider Mappers
# =============================================================================
# Implements RIAI-8278: Revamp Role Management in Keycloak
#
# Architecture:
#   Microsoft Entra only needs ONE role: var.oidc_access_claim_value (e.g. "riai-access")
#
#   Two IDP mappers both match the same Entra role claim, each pointing to a
#   different Keycloak group with different sync strategies:
#
#   1. riai-access-group-mapper  (syncMode = FORCE)
#      → riai-access-group
#      → assigned: authorized_<idp_alias> realm role
#      → purpose: gates the post-broker-login flow on every login
#
#   2. riai-default-group-mapper  (syncMode = IMPORT — first login only)
#      → riai-default-group
#      → assigned roles: controlled by var.keycloak_default_group_mode
#           "permissive"  → all product client roles (managed in products module)
#           "restricted"  → no roles (blank default; admin assigns manually)
#      → purpose: default role set for new users
# =============================================================================

# =============================================================================
# riai-access-group: every authenticated user gets the env-access gate role
# =============================================================================

resource "keycloak_group" "riai_access_group" {
  count    = var.enable_granular_env_access ? 1 : 0
  realm_id = keycloak_realm.riai.id
  name     = "riai-access-group"
}

resource "keycloak_group_roles" "riai_access_group" {
  count    = var.enable_granular_env_access ? 1 : 0
  realm_id = keycloak_realm.riai.id
  group_id = keycloak_group.riai_access_group[0].id
  role_ids = [keycloak_role.authorized_idp[0].id]
}

# Mapper: FORCE sync — re-evaluated on every login to always keep the gate role
resource "keycloak_custom_identity_provider_mapper" "riai_access_group_mapper" {
  count                    = local.sso_oidc_provider_id != "" && var.enable_granular_env_access ? 1 : 0
  realm                    = keycloak_realm.riai.id
  name                     = "riai-access-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = "FORCE"
    "are.claim.values.regex" = "false"
    group                    = "/riai-access-group"
    claims = jsonencode([{ key = "roles", value = var.oidc_access_claim_value }])
  }

  depends_on = [keycloak_group.riai_access_group[0]]
}

# =============================================================================
# riai-default-group: default group assigned only on first login
# =============================================================================

resource "keycloak_group" "riai_default_group" {
  count    = var.enable_granular_env_access ? 1 : 0
  realm_id = keycloak_realm.riai.id
  name     = "riai-default-group"
}

# Mapper: IMPORT sync — only triggered on first login, not on subsequent logins.
# This prevents Keycloak from overwriting manual role adjustments made by admins
# in restricted environments after first login.
resource "keycloak_custom_identity_provider_mapper" "riai_default_group_mapper" {
  count                    = local.sso_oidc_provider_id != "" && var.enable_granular_env_access ? 1 : 0
  realm                    = keycloak_realm.riai.id
  name                     = "riai-default-group-mapper"
  identity_provider_alias  = var.oidc_identity_provider_alias
  identity_provider_mapper = "oidc-advanced-group-idp-mapper"

  extra_config = {
    syncMode                 = "IMPORT"
    "are.claim.values.regex" = "false"
    group                    = "/riai-default-group"
    claims = jsonencode([{ key = "roles", value = var.oidc_access_claim_value }])
  }

  depends_on = [keycloak_group.riai_default_group[0]]
}
