# METADATA
# title: Tool Access Policy
# description: |
#   Tenant-level tool access control with region constraints,
#   data classification checks, and active waiver override support.
#
#   Evaluation model — two phases:
#
#     GATE checks (hard exits, evaluated sequentially):
#       1. Tool existence — tool_id must exist in tenant's tool_rules
#       2. Tool enabled   — tool must not be disabled
#
#     POLICY checks (evaluated independently, all failures reported together):
#       3. Region constraint      — tool's allowed_regions vs input.region
#       4. Data classification    — tool's allowed_classifications vs input.classification_context.data_class
#       5. Role validation        — user's roles vs tool's allowed_roles
#       6. Action validation      — requested action vs tool's allowed_actions
#
#     WAIVER OVERRIDE:
#       If any policy check fails, check for an active waiver that covers the
#       tool + action + classification combination.  If a valid, non-expired
#       waiver exists, the policy allows with waiver metadata attached.
#
#   Input schema:
#     input.tenant_id                             — Tenant identifier
#     input.region                                — Current deployment region
#     input.classification_context.data_class     — Data classification (public, internal, confidential, restricted)
#     input.identity.roles                        — User's roles
#     input.tool.tool_id                          — The tool being accessed
#     input.tool.action                           — Requested action (execute, read, configure)
#
#   Data path (tenant level):
#     data.data.v1.tenants[tenant_id].tool_rules[tool_id]:
#       enabled:                    bool
#       description:                string
#       allowed_regions:            []string  — supports "*" wildcard
#       allowed_classifications:    []string  — supports "*" wildcard
#       allowed_roles:              []string
#       allowed_actions:            []string
#
#   Waiver data path:
#     data.data.v1.tenants[tenant_id].waiver.tool_waiver[tool_id]:
#       waiver_id:      string
#       action:         string
#       classification: string
#       expires_at:     string (RFC3339)
#       approved_by:    string

package authz.v1.access.tool

import rego.v1

default result := {
	"allow": false,
	"reasons": [],
}

# ─── Pass-through: no tool context in the request ────────────────────────────
result := {
	"allow": true,
	"reasons": [],
} if {
	not input.tool
}

# ─── Deny: tool_id is required ──────────────────────────────────────────────
result := {
	"allow": false,
	"reasons": [reason],
} if {
	input.tool
	not input.tool.tool_id
	reason := {
		"code": "TOOL_ID_REQUIRED",
		"message": "Tool ID is required when tool context is provided",
		"source": "tool_access",
	}
}

# ─── Deny: tool not found in tenant's tool_rules ────────────────────────────
result := {
	"allow": false,
	"reasons": [reason],
} if {
	input.tool.tool_id
	input.tenant_id
	not tool_exists
	reason := {
		"code": "TOOL_NOT_FOUND",
		"message": sprintf(
			"Tool '%s' is not registered for tenant '%s'",
			[input.tool.tool_id, input.tenant_id],
		),
		"source": "tool_access",
	}
}

# ─── Deny: tool is disabled ─────────────────────────────────────────────────
result := {
	"allow": false,
	"reasons": [reason],
} if {
	input.tool.tool_id
	input.tenant_id
	tool_exists
	not tool_enabled
	reason := {
		"code": "TOOL_DISABLED",
		"message": sprintf(
			"Tool '%s' is disabled for tenant '%s'",
			[input.tool.tool_id, input.tenant_id],
		),
		"source": "tool_access",
	}
}

# ─── Policy checks: each returns [] (pass) or [reason] (fail) ───────────────

default region_deny := []

region_deny := [reason] if {
	tool_gates_pass
	input.region
	not region_allowed
	reason := {
		"code": "TOOL_REGION_DENIED",
		"message": sprintf(
			"Tool '%s' is not allowed in region '%s'",
			[input.tool.tool_id, input.region],
		),
		"source": "tool_access",
		"tool_id": input.tool.tool_id,
		"region": input.region,
	}
}

default classification_deny := []

classification_deny := [reason] if {
	tool_gates_pass
	input.classification_context
	input.classification_context.data_class
	not classification_allowed
	reason := {
		"code": "TOOL_CLASSIFICATION_DENIED",
		"message": sprintf(
			"Tool '%s' is not allowed for data classification '%s'",
			[input.tool.tool_id, input.classification_context.data_class],
		),
		"source": "tool_access",
		"tool_id": input.tool.tool_id,
		"classification": input.classification_context.data_class,
	}
}

default role_deny := []

role_deny := [reason] if {
	tool_gates_pass
	not role_allowed
	reason := {
		"code": "TOOL_ROLE_DENIED",
		"message": sprintf(
			"None of the user's roles grant access to tool '%s'",
			[input.tool.tool_id],
		),
		"source": "tool_access",
		"tool_id": input.tool.tool_id,
	}
}

default action_deny := []

action_deny := [reason] if {
	tool_gates_pass
	input.tool.action
	not action_allowed
	reason := {
		"code": "TOOL_ACTION_DENIED",
		"message": sprintf(
			"Action '%s' is not allowed on tool '%s'",
			[input.tool.action, input.tool.tool_id],
		),
		"source": "tool_access",
		"tool_id": input.tool.tool_id,
		"action": input.tool.action,
	}
}

# All policy failure reasons combined
policy_deny_reasons := array.concat(
	array.concat(
		array.concat(region_deny, classification_deny),
		role_deny,
	),
	action_deny,
)

# ─── Allow with waiver: policy denied but active waiver overrides ────────────
result := {
	"allow": true,
	"reasons": [],
	"waiver_applied": {
		"waiver_id": active_waiver.waiver_id,
		"expires_at": active_waiver.expires_at,
		"approved_by": active_waiver.approved_by,
		"overridden_reasons": policy_deny_reasons,
	},
} if {
	tool_gates_pass
	count(policy_deny_reasons) > 0
	active_waiver_valid
}

# ─── Deny: one or more policy checks failed (no waiver override) ────────────
result := {
	"allow": false,
	"reasons": policy_deny_reasons,
} if {
	tool_gates_pass
	count(policy_deny_reasons) > 0
	not active_waiver_valid
}

# ─── Allow: gates pass and every policy check passes ─────────────────────────
result := {
	"allow": true,
	"reasons": [],
} if {
	tool_gates_pass
	count(policy_deny_reasons) == 0
}

# ═══════════════════════════════════════════════════════════════════════════════
# Helpers — Tool existence & state
# ═══════════════════════════════════════════════════════════════════════════════

tool_config := data.data.v1.tenants[input.tenant_id].tool_rules[input.tool.tool_id]

tool_exists if {
	data.data.v1.tenants[input.tenant_id].tool_rules[input.tool.tool_id]
}

tool_enabled if {
	tool_config.enabled == true
}

# ═══════════════════════════════════════════════════════════════════════════════
# Helpers — Tool gates (must ALL pass before policy checks run)
# ═══════════════════════════════════════════════════════════════════════════════

tool_gates_pass if {
	input.tool.tool_id
	input.tenant_id
	tool_exists
	tool_enabled
}

# ═══════════════════════════════════════════════════════════════════════════════
# Helpers — Region validation
# ═══════════════════════════════════════════════════════════════════════════════

region_allowed if {
	input.region == tool_config.allowed_regions[_]
}

region_allowed if {
	"*" == tool_config.allowed_regions[_]
}

# No region in request → region check passes
region_allowed if {
	not input.region
}

# ═══════════════════════════════════════════════════════════════════════════════
# Helpers — Data classification validation
# ═══════════════════════════════════════════════════════════════════════════════

classification_allowed if {
	input.classification_context.data_class == tool_config.allowed_classifications[_]
}

classification_allowed if {
	"*" == tool_config.allowed_classifications[_]
}

# ═══════════════════════════════════════════════════════════════════════════════
# Helpers — Role validation
# ═══════════════════════════════════════════════════════════════════════════════

role_allowed if {
	some role in input.identity.roles
	role == tool_config.allowed_roles[_]
}

# ═══════════════════════════════════════════════════════════════════════════════
# Helpers — Action validation
# ═══════════════════════════════════════════════════════════════════════════════

action_allowed if {
	input.tool.action == tool_config.allowed_actions[_]
}

action_allowed if {
	"*" == tool_config.allowed_actions[_]
}

# No action in request → action check passes
action_allowed if {
	not input.tool.action
}

# ═══════════════════════════════════════════════════════════════════════════════
# Helpers — Active waiver lookup and validation
# ═══════════════════════════════════════════════════════════════════════════════

# Look up active waiver for this tool from waiver data
active_waiver := data.data.v1.tenants[input.tenant_id].waiver.tool_waiver[input.tool.tool_id]

# Waiver is valid if it exists and is not expired
active_waiver_valid if {
	active_waiver
	time.parse_rfc3339_ns(active_waiver.expires_at) > time.now_ns()
}

# Waiver covers the requested action (exact match or waiver action = "*")
active_waiver_valid if {
	active_waiver
	time.parse_rfc3339_ns(active_waiver.expires_at) > time.now_ns()
	input.tool.action
	active_waiver.action == input.tool.action
}

# Waiver covers the classification (exact match or waiver classification = "*")
active_waiver_valid if {
	active_waiver
	time.parse_rfc3339_ns(active_waiver.expires_at) > time.now_ns()
	input.classification_context.data_class
	active_waiver.classification == input.classification_context.data_class
}
