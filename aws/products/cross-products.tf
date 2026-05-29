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
# Assigns the enterprise-memory-backend-core dedicated audience scope to the
# integration-hub-backend-core client, so tokens it receives include
# enterprise-memory-backend-core in the aud claim.
#
# keycloak_openid_client_default_scopes and keycloak_openid_client_optional_client_scopes
# are both replace-all resources, so each must list every scope that should
# remain on the client - split to match the realm's scope classifications.

resource "keycloak_openid_client_default_scopes" "integration_hub_backend_enterprise_memory_audience" {
  count     = var.enable_integration_hub && var.enable_enterprise_memory ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.integration_hub[0].keycloak_backend_client_uuid

  # Mirrors the realm's default_default_client_scopes + the dedicated audience scope.
  default_scopes = [
    "acr",
    "basic",
    "email",
    "profile",
    "roles",
    "service-account",
    "web-origins",
    module.enterprise_memory[0].keycloak_backend_audience_scope_name,
  ]
}

resource "keycloak_openid_client_optional_client_scopes" "integration_hub_backend_optional_scopes" {
  count     = var.enable_integration_hub && var.enable_enterprise_memory ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.integration_hub[0].keycloak_backend_client_uuid

  # Mirrors the realm's default_optional_client_scopes to preserve them on the client.
  optional_client_scopes = [
    "address",
    "microprofile-jwt",
    "offline_access",
    "organization",
    "phone",
  ]
}
