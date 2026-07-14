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
# Adds an audience mapper to Integration Hub Backend's dedicated mapper set so
# access tokens include enterprise-memory-backend-core in aud.

resource "keycloak_openid_audience_protocol_mapper" "integration_hub_backend_enterprise_memory_audience" {
  count                    = var.enable_integration_hub && var.enable_enterprise_memory ? 1 : 0
  realm_id                 = local.keycloak_realm_name
  client_id                = module.integration_hub[0].keycloak_backend_client_uuid
  name                     = "enterprise-memory-backend-core-audience"

  included_client_audience = module.enterprise_memory[0].keycloak_backend_client_id
  add_to_access_token      = true
  add_to_id_token          = false
}

# -----------------------------------------------------------------------------
# Integration Hub <-> Marketplace Integration
# -----------------------------------------------------------------------------
# Adds Integration Hub Backend client roles to Marketplace Backend client scope.

resource "keycloak_generic_role_mapper" "marketplace_backend_integration_hub_backend_manager" {
  count     = var.enable_integration_hub && var.enable_marketplace ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.marketplace[0].keycloak_backend_client_uuid
  role_id   = module.integration_hub[0].integration_hub_backend_manager_role_id
}

resource "keycloak_generic_role_mapper" "marketplace_backend_integration_hub_backend_viewer" {
  count     = var.enable_integration_hub && var.enable_marketplace ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.marketplace[0].keycloak_backend_client_uuid
  role_id   = module.integration_hub[0].integration_hub_backend_viewer_role_id
}

# Adds Marketplace Backend client roles to Integration Hub Backend client scope.

resource "keycloak_generic_role_mapper" "integration_hub_backend_marketplace_backend_manager" {
  count     = var.enable_integration_hub && var.enable_marketplace ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.integration_hub[0].keycloak_backend_client_uuid
  role_id   = module.marketplace[0].marketplace_backend_manager_role_id
}

resource "keycloak_generic_role_mapper" "integration_hub_backend_marketplace_backend_admin" {
  count     = var.enable_integration_hub && var.enable_marketplace ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.integration_hub[0].keycloak_backend_client_uuid
  role_id   = module.marketplace[0].marketplace_backend_admin_role_id
}

resource "keycloak_generic_role_mapper" "integration_hub_backend_marketplace_backend_contributor" {
  count     = var.enable_integration_hub && var.enable_marketplace ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.integration_hub[0].keycloak_backend_client_uuid
  role_id   = module.marketplace[0].marketplace_backend_contributor_role_id
}

resource "keycloak_generic_role_mapper" "integration_hub_backend_marketplace_backend_reviewer" {
  count     = var.enable_integration_hub && var.enable_marketplace ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.integration_hub[0].keycloak_backend_client_uuid
  role_id   = module.marketplace[0].marketplace_backend_reviewer_role_id
}

resource "keycloak_generic_role_mapper" "integration_hub_backend_marketplace_backend_user" {
  count     = var.enable_integration_hub && var.enable_marketplace ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.integration_hub[0].keycloak_backend_client_uuid
  role_id   = module.marketplace[0].marketplace_backend_user_role_id
}

resource "keycloak_generic_role_mapper" "integration_hub_backend_marketplace_backend_viewer" {
  count     = var.enable_integration_hub && var.enable_marketplace ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.integration_hub[0].keycloak_backend_client_uuid
  role_id   = module.marketplace[0].marketplace_backend_viewer_role_id
}

# Canvas Web <-> UMP Backend Integration
# Adds an audience mapper to Canvas Web so access tokens include ump-backend-core in aud.

resource "keycloak_openid_audience_protocol_mapper" "canvas_web_ump_backend_audience" {
  count                    = var.enable_canvas && var.enable_ump && startswith(var.environment_name, "ump") ? 1 : 0
  realm_id                 = local.keycloak_realm_name
  client_id                = module.canvas[0].keycloak_client_uuid
  name                     = "ump-backend-core-audience"

  included_client_audience = module.ump[0].keycloak_backend_client_id
  add_to_access_token      = true
  add_to_id_token          = false
}

# Canvas Backend <-> Control Tower Backend Integration
# Adds an audience mapper to Canvas Backend so access tokens include control-tower-backend-core in aud.

resource "keycloak_openid_audience_protocol_mapper" "canvas_backend_control_tower_backend_audience" {
  count                    = var.enable_canvas && var.enable_control_tower ? 1 : 0
  realm_id                 = local.keycloak_realm_name
  client_id                = module.canvas[0].keycloak_backend_client_uuid
  name                     = "control-tower-backend-core-audience"

  included_client_audience = module.control_tower[0].keycloak_backend_client_id
  add_to_access_token      = true
  add_to_id_token          = false
}

# Canvas Backend <-> UMP Backend Integration
# Adds Canvas Backend client roles to UMP Backend client scope.

resource "keycloak_generic_role_mapper" "ump_backend_canvas_backend_manager" {
  count     = var.enable_canvas && var.enable_ump && startswith(var.environment_name, "ump") ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.ump[0].keycloak_backend_client_uuid
  role_id   = module.canvas[0].canvas_backend_manager_role_id
}

resource "keycloak_generic_role_mapper" "ump_backend_canvas_backend_viewer" {
  count     = var.enable_canvas && var.enable_ump && startswith(var.environment_name, "ump") ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.ump[0].keycloak_backend_client_uuid
  role_id   = module.canvas[0].canvas_backend_viewer_role_id
}

# Construct Backend <-> Construct Web Integration
# Adds Construct Web client roles to Construct Backend client scope.

resource "keycloak_generic_role_mapper" "construct_backend_construct_web_manager" {
  count     = var.enable_construct ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.construct_backend[0].id
  role_id   = keycloak_role.construct_manager[0].id
}

resource "keycloak_generic_role_mapper" "construct_backend_construct_web_viewer" {
  count     = var.enable_construct ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.construct_backend[0].id
  role_id   = keycloak_role.construct_viewer[0].id
}

# Construct Backend <-> Integration Hub Backend Integration
# Adds an audience mapper to Construct Backend so access tokens include
# integration-hub-backend-core in aud, and maps Integration Hub Backend
# client roles to Construct Backend client scope.

resource "keycloak_openid_audience_protocol_mapper" "construct_backend_integration_hub_backend_audience" {
  count                    = var.enable_construct && var.enable_integration_hub ? 1 : 0
  realm_id                 = local.keycloak_realm_name
  client_id                = keycloak_openid_client.construct_backend[0].id
  name                     = "integration-hub-backend-core-audience"

  included_client_audience = module.integration_hub[0].keycloak_backend_client_id
  add_to_access_token      = true
  add_to_id_token          = false
}

resource "keycloak_generic_role_mapper" "construct_backend_integration_hub_backend_manager" {
  count     = var.enable_construct && var.enable_integration_hub ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.construct_backend[0].id
  role_id   = module.integration_hub[0].integration_hub_backend_manager_role_id
}

resource "keycloak_generic_role_mapper" "construct_backend_integration_hub_backend_viewer" {
  count     = var.enable_construct && var.enable_integration_hub ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.construct_backend[0].id
  role_id   = module.integration_hub[0].integration_hub_backend_viewer_role_id
}

# Enterprise Memory Backend <-> UMP Backend Integration
# Adds Enterprise Memory Backend manager and viewer roles to UMP Backend client scope.

resource "keycloak_generic_role_mapper" "ump_backend_enterprise_memory_backend_manager" {
  count     = var.enable_ump && var.enable_enterprise_memory ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.ump[0].keycloak_backend_client_uuid
  role_id   = module.enterprise_memory[0].enterprise_memory_backend_manager_role_id
}

resource "keycloak_generic_role_mapper" "ump_backend_enterprise_memory_backend_viewer" {
  count     = var.enable_ump && var.enable_enterprise_memory ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.ump[0].keycloak_backend_client_uuid
  role_id   = module.enterprise_memory[0].enterprise_memory_backend_viewer_role_id
}

# Integration Hub Backend <-> UMP Backend Integration
# Adds Integration Hub Backend manager and viewer roles to UMP Backend client scope.

resource "keycloak_generic_role_mapper" "ump_backend_integration_hub_backend_manager" {
  count     = var.enable_ump && var.enable_integration_hub ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.ump[0].keycloak_backend_client_uuid
  role_id   = module.integration_hub[0].integration_hub_backend_manager_role_id
}

resource "keycloak_generic_role_mapper" "ump_backend_integration_hub_backend_viewer" {
  count     = var.enable_ump && var.enable_integration_hub ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.ump[0].keycloak_backend_client_uuid
  role_id   = module.integration_hub[0].integration_hub_backend_viewer_role_id
}