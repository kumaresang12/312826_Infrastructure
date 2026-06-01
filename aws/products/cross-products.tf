# =============================================================================
# Cross-Product Dependencies
# =============================================================================
# This file contains resources that create dependencies between different
# product modules. These are separated to avoid cyclic dependencies when
# products are enabled/disabled independently.
# =============================================================================

# -----------------------------------------------------------------------------
# Canvas <-> Marketplace Integration
# -----------------------------------------------------------------------------
# Grants Canvas Backend service account the Marketplace Backend admin role,
# allowing Canvas to manage Marketplace resources.

resource "keycloak_openid_client_service_account_role" "canvas_has_marketplace_admin" {
  count = var.enable_canvas && var.enable_marketplace ? 1 : 0

  realm_id                = local.keycloak_realm_name
  service_account_user_id = module.canvas[0].keycloak_backend_service_account_user_id
  client_id               = module.marketplace[0].keycloak_backend_client_uuid
  role                    = module.marketplace[0].backend_admin_role
}

# -----------------------------------------------------------------------------
# Integration Hub <-> Enterprise Memory Integration
# -----------------------------------------------------------------------------
# Adds an audience mapper directly on Integration Hub Backend's dedicated
# client scope so access tokens include enterprise-memory-backend-core in aud.

data "keycloak_openid_client_scope" "integration_hub_backend_dedicated" {
  count     = var.enable_integration_hub && var.enable_enterprise_memory ? 1 : 0
  realm_id  = local.keycloak_realm_name
  name      = "${module.integration_hub[0].keycloak_backend_client_id}-dedicated"
}

resource "keycloak_openid_audience_protocol_mapper" "integration_hub_backend_enterprise_memory_audience" {
  count           = var.enable_integration_hub && var.enable_enterprise_memory ? 1 : 0
  realm_id        = local.keycloak_realm_name
  client_scope_id = data.keycloak_openid_client_scope.integration_hub_backend_dedicated[0].id
  name            = "${module.integration_hub[0].keycloak_backend_client_id}-enterprise-memory-audience"

  included_client_audience = module.enterprise_memory[0].keycloak_backend_client_id
  add_to_access_token      = true
  add_to_id_token          = false
}
