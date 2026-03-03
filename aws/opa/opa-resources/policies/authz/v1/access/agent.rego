package authz.v1.access.agent

import rego.v1

# Agent Access Policy — Tenant Level
# Agent rules live at the tenant level (like region_rules), NOT inside product_rules.
#
# Evaluation model — two phases:
#
#   GATE checks (hard exits, evaluated sequentially):
#     1. Agent existence   — agent_id must exist in tenant's agent_rules
#     2. Agent enabled     — agent must not be disabled
#     3. Client validation — azp + aud must match the agent's associated_clients
#
#   POLICY checks (evaluated independently, all failures reported together):
#     4. Calling agent     — (optional) source_agent_id must be in allowed_calling_agents
#     5. Role validation   — at least one of the user's roles must be in allowed_roles
#     6. Tool access       — (optional) every requested tool must be in allowed_tools
#     7. Connector access  — (optional) every requested connector must be in allowed_connectors
#
#   Each of checks 4-7 is a default-backed complete rule returning [] (pass) or
#   [reason] (fail).  They are combined with array.concat so ALL failures are
#   captured in a single response regardless of which combination is requested.
#
# Input schema:
#   input.tenant_id                  — Tenant identifier
#   input.jwt.azp                    — Authorized party (client ID)
#   input.jwt.aud                    — (Optional) Audience
#   input.identity.roles             — User's roles
#   input.agent.agent_id             — The agent being accessed
#   input.agent.source_agent_id      — (Optional) The calling agent
#   input.agent.tools                — (Optional) List of tool IDs the agent needs
#   input.agent.connectors           — (Optional) List of connector IDs the agent needs
#
# Data path (tenant level):
#   data.data.v1.tenants[tenant_id].agent_rules[agent_id]:
#     enabled:                  bool
#     associated_clients:       [{name, allowed_audience}]   — same format as product clients
#     allowed_roles:            []string
#     allowed_calling_agents:   []string                     — supports "*" wildcard
#     allowed_tools:            []string                     — supports "*" wildcard
#     allowed_connectors:       []string                     — supports "*" wildcard

default result := {
  "allow": false,
  "reasons": []
}

# ─── Pass-through: no agent context in the request ───────────────────────────
result := {
  "allow": true,
  "reasons": []
} if {
  not input.agent
}

# ─── Deny: agent_id is required ─────────────────────────────────────────────
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.agent
  not input.agent.agent_id
  reason := {
    "code": "AGENT_ID_REQUIRED",
    "message": "Agent ID is required when agent context is provided",
    "source": "agent_access"
  }
}

# ─── Deny: agent not found in tenant's agent_rules ──────────────────────────
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.agent.agent_id
  input.tenant_id
  not agent_exists
  reason := {
    "code": "AGENT_NOT_FOUND",
    "message": sprintf(
      "Agent '%s' is not registered for tenant '%s'",
      [input.agent.agent_id, input.tenant_id]
    ),
    "source": "agent_access"
  }
}

# ─── Deny: agent is disabled ────────────────────────────────────────────────
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.agent.agent_id
  input.tenant_id
  agent_exists
  not agent_enabled
  reason := {
    "code": "AGENT_DISABLED",
    "message": sprintf(
      "Agent '%s' is disabled for tenant '%s'",
      [input.agent.agent_id, input.tenant_id]
    ),
    "source": "agent_access"
  }
}

# ─── Deny: JWT is required for agent access ─────────────────────────────────
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.agent.agent_id
  input.tenant_id
  agent_exists
  agent_enabled
  not input.jwt
  reason := {
    "code": "JWT_REQUIRED_FOR_AGENT",
    "message": "JWT claims are required for agent access",
    "source": "agent_access"
  }
}

# ─── Deny: azp claim is required ────────────────────────────────────────────
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.agent.agent_id
  input.tenant_id
  agent_exists
  agent_enabled
  input.jwt
  not input.jwt.azp
  reason := {
    "code": "AZP_REQUIRED_FOR_AGENT",
    "message": "JWT must contain 'azp' claim for agent access",
    "source": "agent_access"
  }
}

# ─── Deny: invalid azp + aud combination for agent ──────────────────────────
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.agent.agent_id
  input.tenant_id
  agent_exists
  agent_enabled
  input.jwt.azp
  not agent_azp_aud_valid
  reason := {
    "code": "AGENT_INVALID_CLIENT",
    "message": sprintf(
      "Client '%s' is not authorized to access agent '%s' in tenant '%s'",
      [input.jwt.azp, input.agent.agent_id, input.tenant_id]
    ),
    "source": "agent_access",
    "jwt_claim": "azp+aud"
  }
}

# ─── Policy checks: each returns [] (pass) or [reason] (fail) ───────────────
#
# Using default-backed complete rules guarantees every check is always
# evaluated independently.  array.concat combines them so ALL failures from
# ANY combination of source_agent_id / role / tools / connectors are captured
# in one response.

default calling_agent_deny := []

calling_agent_deny := [reason] if {
  agent_gates_pass
  input.agent.source_agent_id
  not calling_agent_allowed
  reason := {
    "code": "CALLING_AGENT_NOT_ALLOWED",
    "message": sprintf(
      "Agent '%s' is not authorized to call agent '%s'",
      [input.agent.source_agent_id, input.agent.agent_id]
    ),
    "source": "agent_access",
    "source_agent_id": input.agent.source_agent_id,
    "target_agent_id": input.agent.agent_id
  }
}

default role_deny := []

role_deny := [reason] if {
  agent_gates_pass
  not role_allowed
  reason := {
    "code": "AGENT_ROLE_ACCESS_DENIED",
    "message": sprintf(
      "None of the user's roles grant access to agent '%s'",
      [input.agent.agent_id]
    ),
    "source": "agent_access",
    "agent_id": input.agent.agent_id
  }
}

default tools_deny := []

tools_deny := [reason] if {
  agent_gates_pass
  input.agent.tools
  not all_tools_allowed
  reason := {
    "code": "AGENT_TOOL_ACCESS_DENIED",
    "message": sprintf(
      "Agent '%s' does not have access to one or more requested tools",
      [input.agent.agent_id]
    ),
    "source": "agent_access",
    "agent_id": input.agent.agent_id,
    "denied_tools": denied_tools
  }
}

default connectors_deny := []

connectors_deny := [reason] if {
  agent_gates_pass
  input.agent.connectors
  not all_connectors_allowed
  reason := {
    "code": "AGENT_CONNECTOR_ACCESS_DENIED",
    "message": sprintf(
      "Agent '%s' does not have access to one or more requested connectors",
      [input.agent.agent_id]
    ),
    "source": "agent_access",
    "agent_id": input.agent.agent_id,
    "denied_connectors": denied_connectors
  }
}

# All policy failure reasons combined — always a complete array, never undefined
policy_deny_reasons := array.concat(
  array.concat(
    array.concat(calling_agent_deny, role_deny),
    tools_deny
  ),
  connectors_deny
)

# ─── Deny: one or more policy checks failed (any combination) ────────────────
result := {
  "allow": false,
  "reasons": policy_deny_reasons
} if {
  agent_gates_pass
  count(policy_deny_reasons) > 0
}

# ─── Allow: gates pass and every policy check passes ─────────────────────────
result := {
  "allow": true,
  "reasons": []
} if {
  agent_gates_pass
  count(policy_deny_reasons) == 0
}

# ═══════════════════════════════════════════════════════════════════════════════
# Helpers — Agent existence & state
# ═══════════════════════════════════════════════════════════════════════════════

# Resolve agent config from tenant-level agent_rules
agent_config := data.data.v1.tenants[input.tenant_id].agent_rules[input.agent.agent_id]

agent_exists if {
  data.data.v1.tenants[input.tenant_id].agent_rules[input.agent.agent_id]
}

agent_enabled if {
  agent_config.enabled == true
}

# ═══════════════════════════════════════════════════════════════════════════════
# Helpers — azp + aud validation against agent's associated_clients
# Same logic as jwt.rego uses for product-level validation.
# ═══════════════════════════════════════════════════════════════════════════════

# Case 1: azp matches a client and audience is "null" (no audience required)
agent_azp_aud_valid if {
  some client in agent_config.associated_clients
  client.name == input.jwt.azp
  "null" in client.allowed_audience
  not input.jwt.aud
}

# Case 2: azp matches a client and audience matches an allowed value
agent_azp_aud_valid if {
  some client in agent_config.associated_clients
  client.name == input.jwt.azp
  input.jwt.aud
  input.jwt.aud == client.allowed_audience[_]
  input.jwt.aud != "null"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Helpers — Agent gates (must ALL pass before policy checks run)
# ═══════════════════════════════════════════════════════════════════════════════

agent_gates_pass if {
  input.agent.agent_id
  input.tenant_id
  agent_exists
  agent_enabled
  input.jwt.azp
  agent_azp_aud_valid
}

# ═══════════════════════════════════════════════════════════════════════════════
# Helpers — Calling agent validation
# ═══════════════════════════════════════════════════════════════════════════════

# Source agent found in allowed_calling_agents
calling_agent_allowed if {
  input.agent.source_agent_id == agent_config.allowed_calling_agents[_]
}

# Wildcard: any agent may call
calling_agent_allowed if {
  "*" == agent_config.allowed_calling_agents[_]
}

# ═══════════════════════════════════════════════════════════════════════════════
# Helpers — Role validation
# ═══════════════════════════════════════════════════════════════════════════════

role_allowed if {
  some role in input.identity.roles
  role == agent_config.allowed_roles[_]
}

# ═══════════════════════════════════════════════════════════════════════════════
# Helpers — Tool validation
# ═══════════════════════════════════════════════════════════════════════════════

all_tools_allowed if {
  every tool in input.agent.tools {
    tool_is_allowed(tool)
  }
}

tool_is_allowed(tool) if {
  tool == agent_config.allowed_tools[_]
}

# Wildcard: all tools allowed
tool_is_allowed(_) if {
  "*" == agent_config.allowed_tools[_]
}

# Collect denied tools for the error response
denied_tools := [t |
  some t in input.agent.tools
  not tool_is_allowed(t)
]

# ═══════════════════════════════════════════════════════════════════════════════
# Helpers — Connector validation
# ═══════════════════════════════════════════════════════════════════════════════

all_connectors_allowed if {
  every conn in input.agent.connectors {
    connector_is_allowed(conn)
  }
}

connector_is_allowed(conn) if {
  conn == agent_config.allowed_connectors[_]
}

# Wildcard: all connectors allowed
connector_is_allowed(_) if {
  "*" == agent_config.allowed_connectors[_]
}

# Collect denied connectors for the error response
denied_connectors := [c |
  some c in input.agent.connectors
  not connector_is_allowed(c)
]
