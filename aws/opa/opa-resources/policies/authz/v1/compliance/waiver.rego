package authz.v1.compliance.waiver

import rego.v1

# Waiver Access Policy — Tenant Level
# Controls who can read, list, create, approve, or revoke waivers.
# Informed by the RIAI Waiver Service architecture document.
#
# Waivers are tenant-scoped — the waiver_rules data lives at the tenant level
# (like agent_rules and region_rules), NOT inside product_rules.
#
# Input schema:
#   input.tenant_id                   — Tenant identifier
#   input.identity.roles              — User's roles
#   input.waiver.action               — "read", "list", "create", "approve", "revoke"
#   input.waiver.waiver_id            — (Optional) specific waiver ID for targeted access
#   input.waiver.scope_resource_type  — (Optional) resource type for scoped queries
#   input.waiver.scope_resource_id    — (Optional) resource ID for scoped queries
#
# Data schema (per tenant):
#   data.data.v1.tenants[tenant_id].waiver_rules:
#     actions:
#       read:    { allowed_roles: ["admin", "auditor", "compliance-officer", "user"] }
#       list:    { allowed_roles: ["admin", "auditor", "compliance-officer"] }
#       create:  { allowed_roles: ["tenant-admin", "tenant-developer"] }
#       approve: { allowed_roles: ["security-admin", "platform-admin"] }
#       revoke:  { allowed_roles: ["admin"] }
#
# Active waiver data paths (populated by the Waiver Service sync job):
#   data.data.v1.tenants[tenant_id].waiver.connector_waiver[resource_id]
#   data.data.v1.tenants[tenant_id].waiver.tool_waiver[resource_id]
#   data.data.v1.tenants[tenant_id].waiver.agent_waiver[resource_id]
#   data.data.v1.tenants[tenant_id].waiver.marketplace_waiver[resource_id]
#   data.data.v1.tenants[tenant_id].waiver.asset_waiver[resource_id]

default result := {
  "allow": false,
  "reasons": []
}

# ─── Pass-through: no waiver context in the request ──────────────────────────
# When no waiver input is provided, this policy is not applicable.
result := {
  "allow": true,
  "reasons": []
} if {
  not input.waiver
}

# ─── Deny: waiver action is required ─────────────────────────────────────────
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.waiver
  not input.waiver.action
  reason := {
    "code": "WAIVER_ACTION_REQUIRED",
    "message": "Waiver action is required (read, list, create, approve, revoke)",
    "source": "waiver_access"
  }
}

# ─── Deny: invalid waiver action ─────────────────────────────────────────────
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.waiver.action
  not input.waiver.action in {"read", "list", "create", "approve", "revoke"}
  reason := {
    "code": "INVALID_WAIVER_ACTION",
    "message": sprintf(
      "Invalid waiver action '%s'. Must be one of: read, list, create, approve, revoke",
      [input.waiver.action]
    ),
    "source": "waiver_access"
  }
}

# ─── Deny: waiver_rules not configured for tenant ────────────────────────────
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.waiver.action
  input.waiver.action in {"read", "list", "create", "approve", "revoke"}
  input.tenant_id
  not waiver_rules_exist
  reason := {
    "code": "WAIVER_RULES_NOT_CONFIGURED",
    "message": sprintf(
      "Waiver rules are not configured for tenant '%s'",
      [input.tenant_id]
    ),
    "source": "waiver_access"
  }
}

# ─── Deny: action not configured in waiver_rules ─────────────────────────────
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.waiver.action
  input.waiver.action in {"read", "list", "create", "approve", "revoke"}
  input.tenant_id
  waiver_rules_exist
  not waiver_action_configured(input.waiver.action)
  reason := {
    "code": "WAIVER_ACTION_NOT_CONFIGURED",
    "message": sprintf(
      "Waiver action '%s' is not configured for tenant '%s'",
      [input.waiver.action, input.tenant_id]
    ),
    "source": "waiver_access"
  }
}

# ─── Deny: create requires scope fields (per Waiver Service spec) ────────────
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.waiver.action == "create"
  input.tenant_id
  waiver_rules_exist
  waiver_action_configured("create")
  user_role_has_waiver_access("create")
  not input.waiver.scope_resource_type
  reason := {
    "code": "WAIVER_SCOPE_REQUIRED",
    "message": "Waiver creation requires scope_resource_type (connector, tool, agent, marketplace, asset)",
    "source": "waiver_access"
  }
}

# ─── Allow: user role grants waiver access ────────────────────────────────────
result := {
  "allow": true,
  "reasons": []
} if {
  input.waiver.action
  input.waiver.action in {"read", "list", "approve", "revoke"}
  input.tenant_id
  waiver_rules_exist
  waiver_action_configured(input.waiver.action)
  user_role_has_waiver_access(input.waiver.action)
}

# ─── Allow: create with valid scope ──────────────────────────────────────────
result := {
  "allow": true,
  "reasons": []
} if {
  input.waiver.action == "create"
  input.tenant_id
  waiver_rules_exist
  waiver_action_configured("create")
  user_role_has_waiver_access("create")
  input.waiver.scope_resource_type
}

# ─── Deny: no role grants waiver access ──────────────────────────────────────
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.waiver.action
  input.waiver.action in {"read", "list", "create", "approve", "revoke"}
  input.tenant_id
  waiver_rules_exist
  waiver_action_configured(input.waiver.action)
  not user_role_has_waiver_access(input.waiver.action)
  reason := {
    "code": "WAIVER_ACCESS_DENIED",
    "message": sprintf(
      "None of the user's roles grant '%s' access to waivers for tenant '%s'",
      [input.waiver.action, input.tenant_id]
    ),
    "source": "waiver_access",
    "waiver_action": input.waiver.action
  }
}

# ═══════════════════════════════════════════════════════════════════════════════
# Helper functions
# ═══════════════════════════════════════════════════════════════════════════════

# Check if waiver_rules are configured for the tenant
waiver_rules_exist if {
  data.data.v1.tenants[input.tenant_id].waiver_rules
}

# Check if a specific waiver action is configured
waiver_action_configured(action) if {
  data.data.v1.tenants[input.tenant_id].waiver_rules.actions[action]
}

# Check if any of the user's roles can perform the waiver action
user_role_has_waiver_access(action) if {
  action_config := data.data.v1.tenants[input.tenant_id].waiver_rules.actions[action]
  some role in input.identity.roles
  role == action_config.allowed_roles[_]
}
