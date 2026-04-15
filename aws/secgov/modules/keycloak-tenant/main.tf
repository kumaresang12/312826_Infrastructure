# =============================================================================
# Keycloak Tenant Setup
# =============================================================================
# Creates the tenant testing realm with 4 OIDC clients, 6 test users,
# client roles, and user-to-role assignments. Mirrors the Bruno collection:
#   00-SetupKeycloak/Tenant_X  (02-RealmCreation through 09-ClientRoleScope)
# =============================================================================

# =============================================================================
# Realm
# =============================================================================

resource "keycloak_realm" "tenant" {
  realm        = var.realm_name
  enabled      = true
  display_name = var.realm_name
}

# =============================================================================
# OIDC Clients
# =============================================================================

# marketplace-backend-core: confidential service-account client with
# authorization services enabled (for On-Behalf-Of token exchange).
resource "keycloak_openid_client" "marketplace_backend_core" {
  realm_id    = keycloak_realm.tenant.id
  client_id   = var.marketplace_backend_core_client_id
  name        = var.marketplace_backend_core_client_id
  description = var.marketplace_backend_core_client_id
  enabled     = true

  access_type = "CONFIDENTIAL"

  standard_flow_enabled        = false
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  service_accounts_enabled     = true

  authorization {
    policy_enforcement_mode = "ENFORCING"
    decision_strategy       = "UNANIMOUS"
  }

  full_scope_allowed = false
}

# marketplace-web-core: confidential web client (standard flow + service accounts).
resource "keycloak_openid_client" "marketplace_web_core" {
  realm_id    = keycloak_realm.tenant.id
  client_id   = var.marketplace_web_core_client_id
  name        = var.marketplace_web_core_client_id
  description = var.marketplace_web_core_client_id
  enabled     = true

  access_type = "CONFIDENTIAL"

  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = true
  service_accounts_enabled     = true

  full_scope_allowed = false

  root_url            = "http://example.com"
  admin_url           = "http://example.com/admin"
  valid_redirect_uris = ["http://example.com/*"]
  web_origins         = ["http://example.com"]
}

# canvas-backend-core: confidential service-account client with
# authorization services enabled (for On-Behalf-Of token exchange).
resource "keycloak_openid_client" "canvas_backend_core" {
  realm_id    = keycloak_realm.tenant.id
  client_id   = var.canvas_backend_core_client_id
  name        = var.canvas_backend_core_client_id
  description = var.canvas_backend_core_client_id
  enabled     = true

  access_type = "CONFIDENTIAL"

  standard_flow_enabled        = false
  implicit_flow_enabled        = false
  direct_access_grants_enabled = false
  service_accounts_enabled     = true

  authorization {
    policy_enforcement_mode = "ENFORCING"
    decision_strategy       = "UNANIMOUS"
  }

  full_scope_allowed = false
}

# canvas-web-core: confidential web client (standard flow + service accounts).
resource "keycloak_openid_client" "canvas_web_core" {
  realm_id    = keycloak_realm.tenant.id
  client_id   = var.canvas_web_core_client_id
  name        = var.canvas_web_core_client_id
  description = var.canvas_web_core_client_id
  enabled     = true

  access_type = "CONFIDENTIAL"

  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = true
  service_accounts_enabled     = true

  full_scope_allowed = false

  root_url            = "http://example.com"
  admin_url           = "http://example.com/admin"
  valid_redirect_uris = ["http://example.com/*"]
  web_origins         = ["http://example.com"]
}

# =============================================================================
# Client Roles
# Matches Bruno collection 06-CreateClientRole (CCR-001 through CCR-011)
# =============================================================================

# --- marketplace-web-core roles ---
resource "keycloak_role" "mwc_user" {
  realm_id    = keycloak_realm.tenant.id
  client_id   = keycloak_openid_client.marketplace_web_core.id
  name        = "user"
  description = "User access"
}

resource "keycloak_role" "mwc_admin" {
  realm_id    = keycloak_realm.tenant.id
  client_id   = keycloak_openid_client.marketplace_web_core.id
  name        = "admin"
  description = "Admin access"
}

resource "keycloak_role" "mwc_invalid" {
  realm_id    = keycloak_realm.tenant.id
  client_id   = keycloak_openid_client.marketplace_web_core.id
  name        = "invalid"
  description = "Invalid role — no OPA policy coverage (authorization denial test)"
}

resource "keycloak_role" "mwc_contributor" {
  realm_id    = keycloak_realm.tenant.id
  client_id   = keycloak_openid_client.marketplace_web_core.id
  name        = "contributor"
  description = "Contributor access"
}

# --- marketplace-backend-core roles ---
resource "keycloak_role" "mbc_admin" {
  realm_id    = keycloak_realm.tenant.id
  client_id   = keycloak_openid_client.marketplace_backend_core.id
  name        = "admin"
  description = "Admin access"
}

resource "keycloak_role" "mbc_user" {
  realm_id    = keycloak_realm.tenant.id
  client_id   = keycloak_openid_client.marketplace_backend_core.id
  name        = "user"
  description = "User access"
}

resource "keycloak_role" "mbc_contributor" {
  realm_id    = keycloak_realm.tenant.id
  client_id   = keycloak_openid_client.marketplace_backend_core.id
  name        = "contributor"
  description = "Contributor access"
}

# --- canvas-web-core roles ---
resource "keycloak_role" "cwc_manager" {
  realm_id    = keycloak_realm.tenant.id
  client_id   = keycloak_openid_client.canvas_web_core.id
  name        = "manager"
  description = "Manager access"
}

resource "keycloak_role" "cwc_viewer" {
  realm_id    = keycloak_realm.tenant.id
  client_id   = keycloak_openid_client.canvas_web_core.id
  name        = "viewer"
  description = "Viewer access"
}

# --- canvas-backend-core roles ---
resource "keycloak_role" "cbc_manager" {
  realm_id    = keycloak_realm.tenant.id
  client_id   = keycloak_openid_client.canvas_backend_core.id
  name        = "manager"
  description = "Manager access"
}

resource "keycloak_role" "cbc_viewer" {
  realm_id    = keycloak_realm.tenant.id
  client_id   = keycloak_openid_client.canvas_backend_core.id
  name        = "viewer"
  description = "Viewer access"
}

# =============================================================================
# Test Users (6 users — one per role archetype)
# Matches Bruno collection 03-UserCreation (UC-001 through UC-006)
# =============================================================================

resource "keycloak_user" "admin" {
  realm_id       = keycloak_realm.tenant.id
  username       = var.admin_username
  enabled        = true
  first_name     = "Test"
  last_name      = "Test"
  email          = "${var.admin_username}@example.com"
  email_verified = true

  initial_password {
    value     = var.users_password
    temporary = false
  }
}

resource "keycloak_user" "user" {
  realm_id       = keycloak_realm.tenant.id
  username       = var.user_username
  enabled        = true
  first_name     = "Test"
  last_name      = "Test"
  email          = "${var.user_username}@example.com"
  email_verified = true

  initial_password {
    value     = var.users_password
    temporary = false
  }
}

resource "keycloak_user" "manager" {
  realm_id       = keycloak_realm.tenant.id
  username       = var.manager_username
  enabled        = true
  first_name     = "Test"
  last_name      = "Test"
  email          = "${var.manager_username}@example.com"
  email_verified = true

  initial_password {
    value     = var.users_password
    temporary = false
  }
}

resource "keycloak_user" "viewer" {
  realm_id       = keycloak_realm.tenant.id
  username       = var.viewer_username
  enabled        = true
  first_name     = "Test"
  last_name      = "Test"
  email          = "${var.viewer_username}@example.com"
  email_verified = true

  initial_password {
    value     = var.users_password
    temporary = false
  }
}

resource "keycloak_user" "invalid" {
  realm_id       = keycloak_realm.tenant.id
  username       = var.invalid_username
  enabled        = true
  first_name     = "Test"
  last_name      = "Test"
  email          = "${var.invalid_username}@example.com"
  email_verified = true

  initial_password {
    value     = var.users_password
    temporary = false
  }
}

resource "keycloak_user" "contributor" {
  realm_id       = keycloak_realm.tenant.id
  username       = var.contributor_username
  enabled        = true
  first_name     = "Test"
  last_name      = "Test"
  email          = "${var.contributor_username}@example.com"
  email_verified = true

  initial_password {
    value     = var.users_password
    temporary = false
  }
}

# =============================================================================
# User Role Assignments
# Matches Bruno collection 08-AttachClientRole (ACR-001 through ACR-013)
#
#   admin       → MWC: admin                     MBC: admin
#   user        → MWC: user                      MBC: user
#   manager     → CWC: manager+viewer  CBC: manager+viewer  MBC: admin+user
#   viewer      → CWC: viewer          CBC: viewer          MBC: user
#   invalid     → MWC: invalid
#   contributor → MWC: contributor               MBC: contributor
# =============================================================================

resource "keycloak_user_roles" "admin_roles" {
  realm_id = keycloak_realm.tenant.id
  user_id  = keycloak_user.admin.id
  role_ids = [
    keycloak_role.mwc_admin.id,
    keycloak_role.mbc_admin.id,
  ]
}

resource "keycloak_user_roles" "user_roles" {
  realm_id = keycloak_realm.tenant.id
  user_id  = keycloak_user.user.id
  role_ids = [
    keycloak_role.mwc_user.id,
    keycloak_role.mbc_user.id,
  ]
}

resource "keycloak_user_roles" "manager_roles" {
  realm_id = keycloak_realm.tenant.id
  user_id  = keycloak_user.manager.id
  role_ids = [
    keycloak_role.cwc_manager.id,
    keycloak_role.cwc_viewer.id,
    keycloak_role.cbc_manager.id,
    keycloak_role.cbc_viewer.id,
    keycloak_role.mbc_admin.id,
    keycloak_role.mbc_user.id,
  ]
}

resource "keycloak_user_roles" "viewer_roles" {
  realm_id = keycloak_realm.tenant.id
  user_id  = keycloak_user.viewer.id
  role_ids = [
    keycloak_role.cwc_viewer.id,
    keycloak_role.cbc_viewer.id,
    keycloak_role.mbc_user.id,
  ]
}

resource "keycloak_user_roles" "invalid_roles" {
  realm_id = keycloak_realm.tenant.id
  user_id  = keycloak_user.invalid.id
  role_ids = [
    keycloak_role.mwc_invalid.id,
  ]
}

resource "keycloak_user_roles" "contributor_roles" {
  realm_id = keycloak_realm.tenant.id
  user_id  = keycloak_user.contributor.id
  role_ids = [
    keycloak_role.mwc_contributor.id,
    keycloak_role.mbc_contributor.id,
  ]
}

# =============================================================================
# Region Claim Protocol Mappers (web clients only)
# Matches Bruno collection 05-CreateOIDCClient protocolMappers[region-claim]
#
# The keycloak provider v5 does not support protocol_mappers inline blocks on
# keycloak_openid_client. These are applied via the Keycloak Admin REST API.
# A 409 response (mapper already exists) is treated as success for idempotency.
# The admin password is passed as an environment variable to avoid exposure.
# =============================================================================

resource "null_resource" "mwc_region_mapper" {
  triggers = {
    client_id = keycloak_openid_client.marketplace_web_core.id
    region    = var.region
  }

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    environment = {
      KC_ADMIN_PASSWORD = var.keycloak_admin_password
    }
    command = <<-EOT
      set -e
      KC_URL="${var.keycloak_url}"
      REALM="${var.realm_name}"
      CLIENT_UUID="${keycloak_openid_client.marketplace_web_core.id}"
      REGION="${var.region}"

      TOKEN=$(printf '%s' "$KC_ADMIN_PASSWORD" | curl -sf -X POST "$KC_URL/realms/master/protocol/openid-connect/token" \
        -H "Content-Type: application/x-www-form-urlencoded" \
        --data-urlencode "client_id=admin-cli" \
        --data-urlencode "username=${var.keycloak_admin_user}" \
        --data-urlencode "grant_type=password" \
        --data-urlencode "password@-" \
        | jq -r '.access_token')

      PAYLOAD=$(jq -n \
        --arg region "$REGION" \
        '{name:"region-claim",protocol:"openid-connect",protocolMapper:"oidc-hardcoded-claim-mapper",config:{"claim.name":"region","claim.value":$region,"jsonType.label":"String","access.token.claim":"true","id.token.claim":"true"}}')

      HTTP_STATUS=$(curl -s -o /dev/null -w "%%{http_code}" -X POST \
        -H "Authorization: Bearer $TOKEN" \
        -H "Content-Type: application/json" \
        "$KC_URL/admin/realms/$REALM/clients/$CLIENT_UUID/protocol-mappers/models" \
        -d "$PAYLOAD")

      if [ "$HTTP_STATUS" != "201" ] && [ "$HTTP_STATUS" != "409" ]; then
        echo "Failed to upsert region-claim mapper for MWC: HTTP $HTTP_STATUS"
        exit 1
      fi
      echo "region-claim mapper for MWC: HTTP $HTTP_STATUS (201=created, 409=already exists)"
    EOT
  }

  depends_on = [keycloak_openid_client.marketplace_web_core]
}

resource "null_resource" "cwc_region_mapper" {
  triggers = {
    client_id = keycloak_openid_client.canvas_web_core.id
    region    = var.region
  }

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    environment = {
      KC_ADMIN_PASSWORD = var.keycloak_admin_password
    }
    command = <<-EOT
      set -e
      KC_URL="${var.keycloak_url}"
      REALM="${var.realm_name}"
      CLIENT_UUID="${keycloak_openid_client.canvas_web_core.id}"
      REGION="${var.region}"

      TOKEN=$(printf '%s' "$KC_ADMIN_PASSWORD" | curl -sf -X POST "$KC_URL/realms/master/protocol/openid-connect/token" \
        -H "Content-Type: application/x-www-form-urlencoded" \
        --data-urlencode "client_id=admin-cli" \
        --data-urlencode "username=${var.keycloak_admin_user}" \
        --data-urlencode "grant_type=password" \
        --data-urlencode "password@-" \
        | jq -r '.access_token')

      PAYLOAD=$(jq -n \
        --arg region "$REGION" \
        '{name:"region-claim",protocol:"openid-connect",protocolMapper:"oidc-hardcoded-claim-mapper",config:{"claim.name":"region","claim.value":$region,"jsonType.label":"String","access.token.claim":"true","id.token.claim":"true"}}'))

      HTTP_STATUS=$(curl -s -o /dev/null -w "%%{http_code}" -X POST \
        -H "Authorization: Bearer $TOKEN" \
        -H "Content-Type: application/json" \
        "$KC_URL/admin/realms/$REALM/clients/$CLIENT_UUID/protocol-mappers/models" \
        -d "$PAYLOAD")

      if [ "$HTTP_STATUS" != "201" ] && [ "$HTTP_STATUS" != "409" ]; then
        echo "Failed to upsert region-claim mapper for CWC: HTTP $HTTP_STATUS"
        exit 1
      fi
      echo "region-claim mapper for CWC: HTTP $HTTP_STATUS (201=created, 409=already exists)"
    EOT
  }

  depends_on = [keycloak_openid_client.canvas_web_core]
}

# =============================================================================
# OBO Client Scope Mappings
# Matches Bruno collection 09-ClientRoleScope
#
#   ST-CRS-001: Add MBC roles (admin, user) to CBC's scope
#               → CBC tokens carry the user's MBC roles (OBO exchange)
#   ST-CRS-002: Add CBC roles (manager, viewer) to CWC's scope
#               → CWC tokens carry the user's CBC roles (OBO exchange)
#
# The keycloak provider v5 does not expose a native resource for the
# /clients/{id}/scope-mappings/clients/{otherId} API, so these are applied
# via the Keycloak Admin REST API with local-exec.
# The admin password is passed as an environment variable (not in the command
# string) to avoid exposure in the process list.
# =============================================================================

resource "null_resource" "mbc_roles_to_cbc_scope" {
  triggers = {
    cbc_id       = keycloak_openid_client.canvas_backend_core.id
    mbc_id       = keycloak_openid_client.marketplace_backend_core.id
    mbc_admin_id = keycloak_role.mbc_admin.id
    mbc_user_id  = keycloak_role.mbc_user.id
  }

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    environment = {
      KC_ADMIN_PASSWORD = var.keycloak_admin_password
    }
    command = <<-EOT
      set -e
      KC_URL="${var.keycloak_url}"
      REALM="${var.realm_name}"
      CBC_ID="${keycloak_openid_client.canvas_backend_core.id}"
      MBC_ID="${keycloak_openid_client.marketplace_backend_core.id}"
      MBC_ADMIN_ROLE_ID="${keycloak_role.mbc_admin.id}"
      MBC_USER_ROLE_ID="${keycloak_role.mbc_user.id}"

      TOKEN=$(printf '%s' "$KC_ADMIN_PASSWORD" | curl -sf -X POST "$KC_URL/realms/master/protocol/openid-connect/token" \
        -H "Content-Type: application/x-www-form-urlencoded" \
        --data-urlencode "client_id=admin-cli" \
        --data-urlencode "username=${var.keycloak_admin_user}" \
        --data-urlencode "grant_type=password" \
        --data-urlencode "password@-" \
        | jq -r '.access_token')

      echo "Applying OBO scope mapping: MBC roles (admin, user) → CBC scope..."
      curl -sf -X POST \
        -H "Authorization: Bearer $TOKEN" \
        -H "Content-Type: application/json" \
        "$KC_URL/admin/realms/$REALM/clients/$CBC_ID/scope-mappings/clients/$MBC_ID" \
        -d "[{\"id\":\"$MBC_ADMIN_ROLE_ID\",\"name\":\"admin\"},{\"id\":\"$MBC_USER_ROLE_ID\",\"name\":\"user\"}]"
      echo "Done: MBC roles added to CBC scope."
    EOT
  }

  depends_on = [
    keycloak_role.mbc_admin,
    keycloak_role.mbc_user,
    keycloak_openid_client.canvas_backend_core,
    keycloak_openid_client.marketplace_backend_core,
  ]
}

resource "null_resource" "cbc_roles_to_cwc_scope" {
  triggers = {
    cwc_id         = keycloak_openid_client.canvas_web_core.id
    cbc_id         = keycloak_openid_client.canvas_backend_core.id
    cbc_manager_id = keycloak_role.cbc_manager.id
    cbc_viewer_id  = keycloak_role.cbc_viewer.id
  }

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    environment = {
      KC_ADMIN_PASSWORD = var.keycloak_admin_password
    }
    command = <<-EOT
      set -e
      KC_URL="${var.keycloak_url}"
      REALM="${var.realm_name}"
      CWC_ID="${keycloak_openid_client.canvas_web_core.id}"
      CBC_ID="${keycloak_openid_client.canvas_backend_core.id}"
      CBC_MANAGER_ROLE_ID="${keycloak_role.cbc_manager.id}"
      CBC_VIEWER_ROLE_ID="${keycloak_role.cbc_viewer.id}"

      TOKEN=$(printf '%s' "$KC_ADMIN_PASSWORD" | curl -sf -X POST "$KC_URL/realms/master/protocol/openid-connect/token" \
        -H "Content-Type: application/x-www-form-urlencoded" \
        --data-urlencode "client_id=admin-cli" \
        --data-urlencode "username=${var.keycloak_admin_user}" \
        --data-urlencode "grant_type=password" \
        --data-urlencode "password@-" \
        | jq -r '.access_token')

      echo "Applying OBO scope mapping: CBC roles (manager, viewer) → CWC scope..."
      curl -sf -X POST \
        -H "Authorization: Bearer $TOKEN" \
        -H "Content-Type: application/json" \
        "$KC_URL/admin/realms/$REALM/clients/$CWC_ID/scope-mappings/clients/$CBC_ID" \
        -d "[{\"id\":\"$CBC_MANAGER_ROLE_ID\",\"name\":\"manager\"},{\"id\":\"$CBC_VIEWER_ROLE_ID\",\"name\":\"viewer\"}]"
      echo "Done: CBC roles added to CWC scope."
    EOT
  }

  depends_on = [
    keycloak_role.cbc_manager,
    keycloak_role.cbc_viewer,
    keycloak_openid_client.canvas_web_core,
    keycloak_openid_client.canvas_backend_core,
  ]
}
