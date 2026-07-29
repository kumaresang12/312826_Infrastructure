# =============================================================================
# Granular Environment IDP Login Flow
# =============================================================================
# This file implements the Accenture ESO access control gate:
#
#   1. Realm role (name = local.authorized_idp_role_name) — users must hold this role to
#      complete the external OIDC login flow.
#   2. Post-login flow "deny if no env access" — a CONDITIONAL subflow that
#      checks whether the user has the role and denies access if they do not.
#   3. The flow is assigned to the configured IDP (var.oidc_identity_provider_alias) via
#      `post_broker_login_flow_alias` on `keycloak_oidc_identity_provider`.
#      (That assignment lives in keycloak-setup.tf alongside the IDP resource.)
#
# Operational rule (implemented in products module):
#   Every Entra group that should be allowed into the environment needs a
#   corresponding Keycloak group that is assigned the `authorized_idp`
#   role.  The pre-existing product groups are handled with a temporary
#   assignment in the products module (cross-products.tf).
# =============================================================================

# -----------------------------------------------------------------------------
# State migration: flow-structure resources moved from plain back to counted [0].
# The flow, subflow, and allow-execution are now conditional on
# enable_granular_env_access so that they are not created in environments that
# do not need granular access control.
# -----------------------------------------------------------------------------
moved {
  from = keycloak_authentication_flow.deny_if_no_env_access
  to   = keycloak_authentication_flow.deny_if_no_env_access[0]
}
moved {
  from = keycloak_authentication_subflow.check_env_access
  to   = keycloak_authentication_subflow.check_env_access[0]
}
moved {
  from = keycloak_authentication_execution.check_env_access_allow
  to   = keycloak_authentication_execution.check_env_access_allow[0]
}

# -----------------------------------------------------------------------------
# Realm Role: authorized_idp  (conditional — only when granular access enabled)
# -----------------------------------------------------------------------------

resource "keycloak_role" "authorized_idp" {
  count       = var.enable_granular_env_access ? 1 : 0
  realm_id    = keycloak_realm.riai.id
  name        = local.authorized_idp_role_name
  description = "Grants access through the Accenture ESO IDP post-login flow. Users must have this role to log in via the Accenture OIDC identity provider."
}

# -----------------------------------------------------------------------------
# Post-Login Flow: "deny if no env access"  (conditional — only when granular access enabled)
# -----------------------------------------------------------------------------
# Flow layout:
#
#   [Flow] deny if no env access           (basic-flow)
#     ├── [Subflow] check env access       (CONDITIONAL)
#     │     ├── condition-user-role        (REQUIRED) — negate=true, role=local.authorized_idp_role_name
#     │     └── deny-access-authenticator  (REQUIRED)
#     └── allow-access-authenticator       (REQUIRED)
#
# When enable_granular_env_access = false:
#   None of these resources are created. The IDP uses riai_first_broker_login
#   instead (keycloak-setup.tf).
# -----------------------------------------------------------------------------

resource "keycloak_authentication_flow" "deny_if_no_env_access" {
  count       = var.enable_granular_env_access ? 1 : 0
  realm_id    = keycloak_realm.riai.id
  alias       = "deny if no env access"
  description = "Post-login flow that denies access to users who do not have the ${local.authorized_idp_role_name} realm role."
  provider_id = "basic-flow"
}

# Subflow: check env access (CONDITIONAL)
resource "keycloak_authentication_subflow" "check_env_access" {
  count             = var.enable_granular_env_access ? 1 : 0
  realm_id          = keycloak_realm.riai.id
  alias             = "check env access"
  parent_flow_alias = keycloak_authentication_flow.deny_if_no_env_access[0].alias
  provider_id       = "basic-flow"
  description       = "Denies access if the user does not hold the ${local.authorized_idp_role_name} realm role."
  requirement       = "CONDITIONAL"
  priority          = 10

  depends_on = [keycloak_authentication_flow.deny_if_no_env_access[0]]
}

# Execution 1: Condition — user role
resource "keycloak_authentication_execution" "check_env_access_condition" {
  count             = var.enable_granular_env_access ? 1 : 0
  realm_id          = keycloak_realm.riai.id
  parent_flow_alias = keycloak_authentication_subflow.check_env_access[0].alias
  authenticator     = "conditional-user-role"
  requirement       = "REQUIRED"
  priority          = 10

  depends_on = [keycloak_authentication_subflow.check_env_access[0]]
}

resource "keycloak_authentication_execution_config" "check_env_access_condition" {
  count        = var.enable_granular_env_access ? 1 : 0
  realm_id     = keycloak_realm.riai.id
  execution_id = keycloak_authentication_execution.check_env_access_condition[0].id
  alias        = "check env access condition config"
  config = {
    condUserRole  = keycloak_role.authorized_idp[0].name
    negate = "true"
  }
}

# Execution 2: Deny access — inside the CONDITIONAL
resource "keycloak_authentication_execution" "check_env_access_deny" {
  count             = var.enable_granular_env_access ? 1 : 0
  realm_id          = keycloak_realm.riai.id
  parent_flow_alias = keycloak_authentication_subflow.check_env_access[0].alias
  authenticator     = "deny-access-authenticator"
  requirement       = "REQUIRED"
  priority          = 20

  depends_on = [keycloak_authentication_execution.check_env_access_condition[0]]
}

# Execution 3: Allow access — top-level, sibling of the subflow
resource "keycloak_authentication_execution" "check_env_access_allow" {
  count             = var.enable_granular_env_access ? 1 : 0
  realm_id          = keycloak_realm.riai.id
  parent_flow_alias = keycloak_authentication_flow.deny_if_no_env_access[0].alias
  authenticator     = "allow-access-authenticator"
  requirement       = "REQUIRED"
  priority          = 20

  depends_on = [keycloak_authentication_subflow.check_env_access[0]]
}
