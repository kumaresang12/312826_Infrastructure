# =============================================================================
# Granular Environment IDP Login Flow
# JIRA: [DevOps] Granular Environment IDP Login Flow
# POC Reference: RIAI-5173
# =============================================================================
# This file implements the Accenture ESO access control gate:
#
#   1. Realm role `authorized_accenture_eso` — users must hold this role to
#      complete the Accenture OIDC login flow.
#   2. Post-login flow "deny if no env access" — a CONDITIONAL subflow that
#      checks whether the user has the role and denies access if they do not.
#   3. The flow is assigned to the `accenture-oidc` IDP via
#      `post_broker_login_flow_alias` on `keycloak_oidc_identity_provider`.
#      (That assignment lives in keycloak-setup.tf alongside the IDP resource.)
#
# Operational rule (implemented in products module):
#   Every Entra group that should be allowed into the environment needs a
#   corresponding Keycloak group that is assigned the `authorized_accenture_eso`
#   role.  The pre-existing product groups are handled with a temporary
#   assignment in the products module (cross-products-env-access.tf).
# =============================================================================

# -----------------------------------------------------------------------------
# Realm Role: authorized_accenture_eso
# -----------------------------------------------------------------------------

resource "keycloak_role" "authorized_accenture_eso" {
  realm_id    = keycloak_realm.riai.id
  name        = "authorized_accenture_eso"
  description = "RIAI-5173: Grants access through the Accenture ESO IDP post-login flow. Users must have this role to log in via the Accenture OIDC identity provider."
}

# -----------------------------------------------------------------------------
# Post-Login Flow: "deny if no env access"
# -----------------------------------------------------------------------------
# Flow layout:
#
#   [Flow] deny if no env access           (basic-flow)
#     ├── [Subflow] check env access       (CONDITIONAL)
#     │     ├── condition-user-role        (REQUIRED) — negate=true, role=authorized_accenture_eso
#     │     └── deny-access-authenticator  (REQUIRED)
#     └── allow-access-authenticator       (REQUIRED)
#
# Semantics: if the user does NOT have `authorized_accenture_eso`, the condition
# passes (negate=true), the subflow executes, and deny-access fires.
# If the user DOES have the role, the condition fails, the subflow is skipped,
# and allow-access at the top level completes the flow normally.
# -----------------------------------------------------------------------------

resource "keycloak_authentication_flow" "deny_if_no_env_access" {
  realm_id    = keycloak_realm.riai.id
  alias       = "deny if no env access"
  description = "RIAI-5173: Post-login flow that denies access to users who do not have the authorized_accenture_eso realm role."
  provider_id = "basic-flow"
}

# Subflow: check env access (CONDITIONAL)
resource "keycloak_authentication_subflow" "check_env_access" {
  realm_id          = keycloak_realm.riai.id
  alias             = "check env access"
  parent_flow_alias = keycloak_authentication_flow.deny_if_no_env_access.alias
  provider_id       = "basic-flow"
  description       = "Denies access if the user does not hold the authorized_accenture_eso realm role."
  requirement       = "CONDITIONAL"
  priority          = 10

  depends_on = [keycloak_authentication_flow.deny_if_no_env_access]
}

# Execution 1: Condition — user role (checks for absence of authorized_accenture_eso)
resource "keycloak_authentication_execution" "check_env_access_condition" {
  realm_id          = keycloak_realm.riai.id
  parent_flow_alias = keycloak_authentication_subflow.check_env_access.alias
  authenticator     = "conditional-user-role"
  requirement       = "REQUIRED"
  priority          = 10

  depends_on = [keycloak_authentication_subflow.check_env_access]
}

resource "keycloak_authentication_execution_config" "check_env_access_condition" {
  realm_id     = keycloak_realm.riai.id
  execution_id = keycloak_authentication_execution.check_env_access_condition.id
  alias        = "check env access condition config"
  config = {
    roles  = keycloak_role.authorized_accenture_eso.name
    negate = "true"
  }
}

# Execution 2: Deny access — inside the CONDITIONAL subflow
resource "keycloak_authentication_execution" "check_env_access_deny" {
  realm_id          = keycloak_realm.riai.id
  parent_flow_alias = keycloak_authentication_subflow.check_env_access.alias
  authenticator     = "deny-access-authenticator"
  requirement       = "REQUIRED"
  priority          = 20

  depends_on = [keycloak_authentication_execution.check_env_access_condition]
}

# Execution 3: Allow access — top-level, sibling of the subflow
resource "keycloak_authentication_execution" "check_env_access_allow" {
  realm_id          = keycloak_realm.riai.id
  parent_flow_alias = keycloak_authentication_flow.deny_if_no_env_access.alias
  authenticator     = "allow-access-authenticator"
  requirement       = "REQUIRED"
  priority          = 20

  depends_on = [keycloak_authentication_subflow.check_env_access]
}
