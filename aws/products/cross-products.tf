# =============================================================================
# Cross-Product Dependencies
# =============================================================================
# This file contains resources that create dependencies between different
# product modules. These are separated to avoid cyclic dependencies when
# products are enabled/disabled independently.
#
# Active modules: canvas, control-plane, enterprise-memory, integration-hub, tools
# =============================================================================

# -----------------------------------------------------------------------------
# Integration Hub <-> Enterprise Memory Integration
# -----------------------------------------------------------------------------
# Adds Integration Hub Backend client roles to Enterprise Memory Backend client scope.

resource "keycloak_generic_role_mapper" "enterprise_memory_backend_integration_hub_backend_manager" {
  count     = var.enable_integration_hub && var.enable_enterprise_memory ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.enterprise_memory[0].keycloak_backend_client_uuid
  role_id   = module.integration_hub[0].integration_hub_backend_manager_role_id
}

resource "keycloak_generic_role_mapper" "enterprise_memory_backend_integration_hub_backend_viewer" {
  count     = var.enable_integration_hub && var.enable_enterprise_memory ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.enterprise_memory[0].keycloak_backend_client_uuid
  role_id   = module.integration_hub[0].integration_hub_backend_viewer_role_id
}

# -----------------------------------------------------------------------------
# Canvas Backend <-> Control Plane Backend Integration
# -----------------------------------------------------------------------------
# Adds Control Plane Backend client roles to Canvas Backend client scope.

resource "keycloak_generic_role_mapper" "canvas_backend_control_plane_backend_manager" {
  count     = var.enable_canvas && var.enable_control_plane ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.canvas[0].keycloak_backend_client_uuid
  role_id   = module.control_plane[0].control_plane_backend_manager_role_id
}

resource "keycloak_generic_role_mapper" "canvas_backend_control_plane_backend_viewer" {
  count     = var.enable_canvas && var.enable_control_plane ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.canvas[0].keycloak_backend_client_uuid
  role_id   = module.control_plane[0].control_plane_backend_viewer_role_id
}

# -----------------------------------------------------------------------------
# Canvas Backend <-> Tools Backend Integration
# -----------------------------------------------------------------------------
# Adds Tools Backend client roles to Canvas Backend client scope.

resource "keycloak_generic_role_mapper" "canvas_backend_tools_backend_manager" {
  count     = var.enable_canvas && var.enable_tools ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.canvas[0].keycloak_backend_client_uuid
  role_id   = module.tools[0].tools_backend_manager_role_id
}

resource "keycloak_generic_role_mapper" "canvas_backend_tools_backend_viewer" {
  count     = var.enable_canvas && var.enable_tools ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.canvas[0].keycloak_backend_client_uuid
  role_id   = module.tools[0].tools_backend_viewer_role_id
}

# -----------------------------------------------------------------------------
# Integration Hub Backend <-> Control Plane Backend Integration
# -----------------------------------------------------------------------------
# Adds Control Plane Backend client roles to Integration Hub Backend client scope.

resource "keycloak_generic_role_mapper" "integration_hub_backend_control_plane_backend_manager" {
  count     = var.enable_integration_hub && var.enable_control_plane ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.integration_hub[0].keycloak_backend_client_uuid
  role_id   = module.control_plane[0].control_plane_backend_manager_role_id
}

resource "keycloak_generic_role_mapper" "integration_hub_backend_control_plane_backend_viewer" {
  count     = var.enable_integration_hub && var.enable_control_plane ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.integration_hub[0].keycloak_backend_client_uuid
  role_id   = module.control_plane[0].control_plane_backend_viewer_role_id
}

# -----------------------------------------------------------------------------
# Canvas Backend <-> Integration Hub Backend Integration
# -----------------------------------------------------------------------------
# Adds Integration Hub Backend client roles to Canvas Backend client scope.

resource "keycloak_generic_role_mapper" "canvas_backend_integration_hub_backend_manager" {
  count     = var.enable_canvas && var.enable_integration_hub ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.canvas[0].keycloak_backend_client_uuid
  role_id   = module.integration_hub[0].integration_hub_backend_manager_role_id
}

resource "keycloak_generic_role_mapper" "canvas_backend_integration_hub_backend_viewer" {
  count     = var.enable_canvas && var.enable_integration_hub ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.canvas[0].keycloak_backend_client_uuid
  role_id   = module.integration_hub[0].integration_hub_backend_viewer_role_id
}

# -----------------------------------------------------------------------------
# Canvas Backend <-> Enterprise Memory Backend Integration
# -----------------------------------------------------------------------------
# Adds Enterprise Memory Backend client roles to Canvas Backend client scope.

resource "keycloak_generic_role_mapper" "canvas_backend_enterprise_memory_backend_manager" {
  count     = var.enable_canvas && var.enable_enterprise_memory ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.canvas[0].keycloak_backend_client_uuid
  role_id   = module.enterprise_memory[0].enterprise_memory_backend_manager_role_id
}

resource "keycloak_generic_role_mapper" "canvas_backend_enterprise_memory_backend_viewer" {
  count     = var.enable_canvas && var.enable_enterprise_memory ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.canvas[0].keycloak_backend_client_uuid
  role_id   = module.enterprise_memory[0].enterprise_memory_backend_viewer_role_id
}

# -----------------------------------------------------------------------------
# authorized_idp role lookup (defined in keycloak module)
# Used by products module groups that reference the env-access gate role.
# -----------------------------------------------------------------------------

data "keycloak_role" "authorized_idp" {
  count    = var.enable_granular_env_access ? 1 : 0
  realm_id = local.keycloak_realm_name
  name     = local.authorized_idp_role_name
}

# -----------------------------------------------------------------------------
# SecGov role lookups (defined in secgov module — separate Terraform root)
# Looked up via data sources to avoid cross-module resource references.
# -----------------------------------------------------------------------------

data "keycloak_openid_client" "secgov_backend_core" {
  count     = var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = "sec-gov-control-plane-backend-core"
}

data "keycloak_role" "workspace_admin" {
  count     = var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core[0].id
  name      = "workspace-admin"
}

# -----------------------------------------------------------------------------
# riai-default-group: permissive role assignments (RIAI-8278)
# -----------------------------------------------------------------------------
# The riai-default-group is created in the keycloak module and mapped from the
# riai-access Entra role on first login (syncMode = IMPORT).
#
# In "permissive" mode (dev/test environments): every enabled product's client
# roles are assigned to the group so new users immediately have full access.
# In "restricted" mode (demo/client environments): the group remains empty and
# admins assign roles manually after a user's first login.
#
# Set via GitHub environment variable: KEYCLOAK_DEFAULT_GROUP_MODE
# Terraform variable: keycloak_default_group_mode (values: permissive | restricted)
# -----------------------------------------------------------------------------

data "keycloak_group" "riai_default_group" {
  count    = var.enable_granular_env_access ? 1 : 0
  realm_id = local.keycloak_realm_name
  name     = "riai-default-group"
}

resource "keycloak_group_roles" "riai_default_group_roles" {
  count    = var.keycloak_default_group_mode == "permissive" && var.enable_granular_env_access ? 1 : 0
  realm_id = local.keycloak_realm_name
  group_id = data.keycloak_group.riai_default_group[0].id

  role_ids = compact([
    # --- SecGov Platform Roles ---
    var.enable_secgov ? data.keycloak_role.workspace_admin[0].id : null,

    # --- Canvas ---
    var.enable_canvas ? module.canvas[0].canvas_web_manager_role_id : null,
    var.enable_canvas ? module.canvas[0].canvas_web_viewer_role_id : null,
    var.enable_canvas ? module.canvas[0].canvas_backend_manager_role_id : null,
    var.enable_canvas ? module.canvas[0].canvas_backend_viewer_role_id : null,

    # --- Enterprise Memory ---
    var.enable_enterprise_memory ? module.enterprise_memory[0].enterprise_memory_manager_role_id : null,
    var.enable_enterprise_memory ? module.enterprise_memory[0].enterprise_memory_viewer_role_id : null,
    var.enable_enterprise_memory ? module.enterprise_memory[0].enterprise_memory_backend_manager_role_id : null,
    var.enable_enterprise_memory ? module.enterprise_memory[0].enterprise_memory_backend_viewer_role_id : null,

    # --- Integration Hub ---
    var.enable_integration_hub ? module.integration_hub[0].integration_hub_manager_role_id : null,
    var.enable_integration_hub ? module.integration_hub[0].integration_hub_viewer_role_id : null,
    var.enable_integration_hub ? module.integration_hub[0].integration_hub_backend_manager_role_id : null,
    var.enable_integration_hub ? module.integration_hub[0].integration_hub_backend_viewer_role_id : null,
    var.enable_integration_hub ? module.integration_hub[0].broker_read_token_role_id : null,

    # --- Control Plane ---
    var.enable_control_plane ? module.control_plane[0].control_plane_web_manager_role_id : null,
    var.enable_control_plane ? module.control_plane[0].control_plane_web_viewer_role_id : null,
    var.enable_control_plane ? module.control_plane[0].control_plane_backend_manager_role_id : null,
    var.enable_control_plane ? module.control_plane[0].control_plane_backend_viewer_role_id : null,

    # --- Tools ---
    var.enable_tools ? module.tools[0].tools_backend_manager_role_id : null,
    var.enable_tools ? module.tools[0].tools_backend_viewer_role_id : null,
  ])
}
