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
  count     = var.enable_canvas && var.enable_ump && startswith(var.environment_name, "ump") ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.canvas[0].keycloak_client_uuid
  name      = "ump-backend-core-audience"

  included_client_audience = module.ump[0].keycloak_backend_client_id
  add_to_access_token      = true
  add_to_id_token          = false
}

# Canvas Backend <-> Control Tower Backend Integration
# Adds an audience mapper to Canvas Backend so access tokens include control-tower-backend-core in aud.

resource "keycloak_openid_audience_protocol_mapper" "canvas_backend_control_tower_backend_audience" {
  count     = var.enable_canvas && var.enable_control_tower ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.canvas[0].keycloak_backend_client_uuid
  name      = "control-tower-backend-core-audience"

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

# Canvas Backend <-> Control Plane Backend Integration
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

# Canvas Backend <-> Tools Backend Integration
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

# Integration Hub Backend <-> Control Plane Backend Integration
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

# Marketplace Backend <-> Control Plane Backend Integration
# Adds Control Plane Backend client roles to Marketplace Backend client scope.

resource "keycloak_generic_role_mapper" "marketplace_backend_control_plane_backend_manager" {
  count     = var.enable_marketplace && var.enable_control_plane ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.marketplace[0].keycloak_backend_client_uuid
  role_id   = module.control_plane[0].control_plane_backend_manager_role_id
}

resource "keycloak_generic_role_mapper" "marketplace_backend_control_plane_backend_viewer" {
  count     = var.enable_marketplace && var.enable_control_plane ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.marketplace[0].keycloak_backend_client_uuid
  role_id   = module.control_plane[0].control_plane_backend_viewer_role_id
}

# Canvas Backend <-> Integration Hub Backend Integration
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

# Canvas Backend <-> Enterprise Memory Backend Integration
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

data "keycloak_role" "secgov_tenant_admin" {
  count     = var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core[0].id
  name      = "tenant-admin"
}

data "keycloak_role" "secgov_audit_viewer" {
  count     = var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core[0].id
  name      = "audit-viewer"
}

data "keycloak_role" "secgov_security_admin" {
  count     = var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core[0].id
  name      = "security-admin"
}

data "keycloak_role" "secgov_platform_admin" {
  count     = var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core[0].id
  name      = "platform-admin"
}

data "keycloak_role" "secgov_tenant_policy_manager" {
  count     = var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core[0].id
  name      = "tenant-policy-manager"
}

data "keycloak_role" "secgov_tenant_developer" {
  count     = var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core[0].id
  name      = "tenant-developer"
}

data "keycloak_role" "secgov_control_plane_opa_manager" {
  count     = var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core[0].id
  name      = "control-plane-opa-manager"
}

data "keycloak_role" "secgov_control_tower_opa_manager" {
  count     = var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core[0].id
  name      = "control-tower-opa-manager"
}

data "keycloak_role" "secgov_hub_opa_manager" {
  count     = var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core[0].id
  name      = "hub-opa-manager"
}

data "keycloak_role" "secgov_canvas_opa_manager" {
  count     = var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core[0].id
  name      = "canvas-opa-manager"
}

data "keycloak_role" "secgov_ump_opa_manager" {
  count     = var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core[0].id
  name      = "ump-opa-manager"
}

data "keycloak_role" "secgov_marketplace_opa_manager" {
  count     = var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core[0].id
  name      = "marketplace-opa-manager"
}

data "keycloak_role" "secgov_enterprise_memory_opa_manager" {
  count     = var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = data.keycloak_openid_client.secgov_backend_core[0].id
  name      = "enterprise-memory-opa-manager"
}

# -----------------------------------------------------------------------------
# Control Plane Backend <-> SecGov Backend Integration
# -----------------------------------------------------------------------------
# Adds SecGov Backend client roles to Control Plane Backend client scope so
# Control Plane can perform token exchange into sec-gov-control-plane-backend-core.

resource "keycloak_generic_role_mapper" "control_plane_backend_secgov_workspace_admin" {
  count     = var.enable_control_plane && var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.control_plane[0].keycloak_backend_client_uuid
  role_id   = data.keycloak_role.workspace_admin[0].id
}

resource "keycloak_generic_role_mapper" "control_plane_backend_secgov_tenant_admin" {
  count     = var.enable_control_plane && var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.control_plane[0].keycloak_backend_client_uuid
  role_id   = data.keycloak_role.secgov_tenant_admin[0].id
}

resource "keycloak_generic_role_mapper" "control_plane_backend_secgov_audit_viewer" {
  count     = var.enable_control_plane && var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.control_plane[0].keycloak_backend_client_uuid
  role_id   = data.keycloak_role.secgov_audit_viewer[0].id
}

resource "keycloak_generic_role_mapper" "control_plane_backend_secgov_security_admin" {
  count     = var.enable_control_plane && var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.control_plane[0].keycloak_backend_client_uuid
  role_id   = data.keycloak_role.secgov_security_admin[0].id
}

resource "keycloak_generic_role_mapper" "control_plane_backend_secgov_platform_admin" {
  count     = var.enable_control_plane && var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.control_plane[0].keycloak_backend_client_uuid
  role_id   = data.keycloak_role.secgov_platform_admin[0].id
}

resource "keycloak_generic_role_mapper" "control_plane_backend_secgov_tenant_policy_manager" {
  count     = var.enable_control_plane && var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.control_plane[0].keycloak_backend_client_uuid
  role_id   = data.keycloak_role.secgov_tenant_policy_manager[0].id
}

resource "keycloak_generic_role_mapper" "control_plane_backend_secgov_tenant_developer" {
  count     = var.enable_control_plane && var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.control_plane[0].keycloak_backend_client_uuid
  role_id   = data.keycloak_role.secgov_tenant_developer[0].id
}

resource "keycloak_generic_role_mapper" "control_plane_backend_secgov_control_plane_opa_manager" {
  count     = var.enable_control_plane && var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.control_plane[0].keycloak_backend_client_uuid
  role_id   = data.keycloak_role.secgov_control_plane_opa_manager[0].id
}

resource "keycloak_generic_role_mapper" "control_plane_backend_secgov_control_tower_opa_manager" {
  count     = var.enable_control_plane && var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.control_plane[0].keycloak_backend_client_uuid
  role_id   = data.keycloak_role.secgov_control_tower_opa_manager[0].id
}

resource "keycloak_generic_role_mapper" "control_plane_backend_secgov_hub_opa_manager" {
  count     = var.enable_control_plane && var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.control_plane[0].keycloak_backend_client_uuid
  role_id   = data.keycloak_role.secgov_hub_opa_manager[0].id
}

resource "keycloak_generic_role_mapper" "control_plane_backend_secgov_canvas_opa_manager" {
  count     = var.enable_control_plane && var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.control_plane[0].keycloak_backend_client_uuid
  role_id   = data.keycloak_role.secgov_canvas_opa_manager[0].id
}

resource "keycloak_generic_role_mapper" "control_plane_backend_secgov_ump_opa_manager" {
  count     = var.enable_control_plane && var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.control_plane[0].keycloak_backend_client_uuid
  role_id   = data.keycloak_role.secgov_ump_opa_manager[0].id
}

resource "keycloak_generic_role_mapper" "control_plane_backend_secgov_marketplace_opa_manager" {
  count     = var.enable_control_plane && var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.control_plane[0].keycloak_backend_client_uuid
  role_id   = data.keycloak_role.secgov_marketplace_opa_manager[0].id
}

resource "keycloak_generic_role_mapper" "control_plane_backend_secgov_enterprise_memory_opa_manager" {
  count     = var.enable_control_plane && var.enable_secgov ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.control_plane[0].keycloak_backend_client_uuid
  role_id   = data.keycloak_role.secgov_enterprise_memory_opa_manager[0].id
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

    # --- Marketplace ---
    var.enable_marketplace ? module.marketplace[0].marketplace_admin_client_role_id : null,
    var.enable_marketplace ? module.marketplace[0].marketplace_contributor_client_role_id : null,
    var.enable_marketplace ? module.marketplace[0].marketplace_reviewer_client_role_id : null,
    var.enable_marketplace ? module.marketplace[0].marketplace_user_client_role_id : null,
    var.enable_marketplace ? module.marketplace[0].marketplace_backend_admin_role_id : null,
    var.enable_marketplace ? module.marketplace[0].marketplace_backend_contributor_role_id : null,
    var.enable_marketplace ? module.marketplace[0].marketplace_backend_reviewer_role_id : null,
    var.enable_marketplace ? module.marketplace[0].marketplace_backend_user_role_id : null,

    # --- Control Tower ---
    var.enable_control_tower ? module.control_tower[0].control_tower_manager_role_id : null,
    var.enable_control_tower ? module.control_tower[0].control_tower_viewer_role_id : null,
    var.enable_control_tower ? module.control_tower[0].control_tower_backend_manager_role_id : null,
    var.enable_control_tower ? module.control_tower[0].control_tower_backend_viewer_role_id : null,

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

    # --- UMP ---
    var.enable_ump ? module.ump[0].ump_manager_role_id : null,
    var.enable_ump ? module.ump[0].ump_viewer_role_id : null,
    var.enable_ump ? module.ump[0].ump_backend_manager_role_id : null,
    var.enable_ump ? module.ump[0].ump_backend_viewer_role_id : null,

    # --- Tools ---
    var.enable_tools ? module.tools[0].tools_backend_manager_role_id : null,
    var.enable_tools ? module.tools[0].tools_backend_viewer_role_id : null,

    # --- Talent Acquisition ---
    var.enable_talent_acquisition ? module.talent_acquisition[0].talent_acquisition_manager_role_id : null,
    var.enable_talent_acquisition ? module.talent_acquisition[0].talent_acquisition_viewer_role_id : null,
    var.enable_talent_acquisition ? module.talent_acquisition[0].talent_acquisition_backend_manager_role_id : null,
    var.enable_talent_acquisition ? module.talent_acquisition[0].talent_acquisition_backend_viewer_role_id : null,

    # --- Connectors ---
    var.enable_connectors ? keycloak_role.connectors_backend_manager[0].id : null,
    var.enable_connectors ? keycloak_role.connectors_backend_viewer[0].id : null,
  ])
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

# Enterprise Memory Backend <-> UMP Backend Integration
# Adds UMP Backend client roles to Enterprise Memory Backend client scope.

resource "keycloak_generic_role_mapper" "enterprise_memory_backend_ump_backend_manager" {
  count     = var.enable_ump && var.enable_enterprise_memory ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.enterprise_memory[0].keycloak_backend_client_uuid
  role_id   = module.ump[0].ump_backend_manager_role_id
}

resource "keycloak_generic_role_mapper" "enterprise_memory_backend_ump_backend_viewer" {
  count     = var.enable_ump && var.enable_enterprise_memory ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.enterprise_memory[0].keycloak_backend_client_uuid
  role_id   = module.ump[0].ump_backend_viewer_role_id
}
# Construct Backend <-> Integration Hub Backend Integration
# Adds an audience mapper to Construct Backend so access tokens include
# integration-hub-backend-core in aud, and maps Integration Hub Backend
# client roles to Construct Backend client scope.

resource "keycloak_openid_audience_protocol_mapper" "construct_backend_integration_hub_backend_audience" {
  count     = var.enable_construct && var.enable_integration_hub ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = keycloak_openid_client.construct_backend[0].id
  name      = "integration-hub-backend-core-audience"

  included_client_audience = module.integration_hub[0].keycloak_backend_client_id
  add_to_access_token      = true
  add_to_id_token          = false
}

# Integration Hub Backend <-> UMP Backend Integration
# Adds UMP Backend client roles to Integration Hub Backend client scope.
resource "keycloak_generic_role_mapper" "integration_hub_backend_ump_backend_manager" {
  count     = var.enable_integration_hub && var.enable_ump && startswith(var.environment_name, "ump") ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.integration_hub[0].keycloak_backend_client_uuid
  role_id   = module.ump[0].ump_backend_manager_role_id
}

resource "keycloak_generic_role_mapper" "integration_hub_backend_ump_backend_viewer" {
  count     = var.enable_integration_hub && var.enable_ump && startswith(var.environment_name, "ump") ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.integration_hub[0].keycloak_backend_client_uuid
  role_id   = module.ump[0].ump_backend_viewer_role_id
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

# -----------------------------------------------------------------------------
# Canvas Backend <-> Marketplace Integration
# -----------------------------------------------------------------------------
# Adds Marketplace Backend client roles to Canvas Backend client scope so
# Canvas can call Marketplace on behalf of users (OBO / Canvas → Marketplace flow).

resource "keycloak_generic_role_mapper" "canvas_backend_marketplace_backend_manager" {
  count     = var.enable_canvas && var.enable_marketplace ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.canvas[0].keycloak_backend_client_uuid
  role_id   = module.marketplace[0].marketplace_backend_manager_role_id
}

resource "keycloak_generic_role_mapper" "canvas_backend_marketplace_backend_admin" {
  count     = var.enable_canvas && var.enable_marketplace ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.canvas[0].keycloak_backend_client_uuid
  role_id   = module.marketplace[0].marketplace_backend_admin_role_id
}

resource "keycloak_generic_role_mapper" "canvas_backend_marketplace_backend_contributor" {
  count     = var.enable_canvas && var.enable_marketplace ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.canvas[0].keycloak_backend_client_uuid
  role_id   = module.marketplace[0].marketplace_backend_contributor_role_id
}

resource "keycloak_generic_role_mapper" "canvas_backend_marketplace_backend_reviewer" {
  count     = var.enable_canvas && var.enable_marketplace ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.canvas[0].keycloak_backend_client_uuid
  role_id   = module.marketplace[0].marketplace_backend_reviewer_role_id
}

resource "keycloak_generic_role_mapper" "canvas_backend_marketplace_backend_user" {
  count     = var.enable_canvas && var.enable_marketplace ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.canvas[0].keycloak_backend_client_uuid
  role_id   = module.marketplace[0].marketplace_backend_user_role_id
}

resource "keycloak_generic_role_mapper" "canvas_backend_marketplace_backend_viewer" {
  count     = var.enable_canvas && var.enable_marketplace ? 1 : 0
  realm_id  = local.keycloak_realm_name
  client_id = module.canvas[0].keycloak_backend_client_uuid
  role_id   = module.marketplace[0].marketplace_backend_viewer_role_id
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