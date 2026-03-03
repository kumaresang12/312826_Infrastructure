package authz.v1.decision

import rego.v1

# Aggregate all policy results
policies := {
  "tenant_isolation": data.authz.v1.identity.tenant.result,
  "product_access": data.authz.v1.identity.product.result,
  "jwt_validation": data.authz.v1.identity.jwt.result,
  "api_access": data.authz.v1.access.api.result,
  "graphql_access": data.authz.v1.access.graphql.result,
  "agent_access": data.authz.v1.access.agent.result,
  "connector_access": data.authz.v1.access.connector.result,
  "tool_access": data.authz.v1.access.tool.result,
  "rbac": data.authz.v1.compliance.rbac.result,
  "residency": data.authz.v1.compliance.residency.result,
  "waiver_access": data.authz.v1.compliance.waiver.result,
}

default allow := false

# Allow only if all policies allow
allow if {
  every _, value in policies {
    value.allow == true
  }
}

# Collect all denial reasons
deny_reasons := [r |
  some p
  r := policies[p].reasons[_]
]

# Collect policies that denied without reasons
policies_denied_without_reasons := [p |
  some p
  policies[p].allow == false
  count(policies[p].reasons) == 0
]

# Build comprehensive reasons including policies that denied without explicit reasons
all_reasons := array.concat(deny_reasons, [r |
  some p in policies_denied_without_reasons
  r := {
    "code": "POLICY_DENIED_NO_REASON",
    "message": sprintf("Policy '%s' denied access without providing a reason", [p]),
    "source": p
  }
])

# Get tenant_id or "unknown" if not provided
tenant_id_value := input.tenant_id if {
  input.tenant_id
}

tenant_id_value := "unknown" if {
  not input.tenant_id
}

# Extract trace context if provided (for logging and correlation)
trace_context := input.trace_context if {
  input.trace_context
}

trace_context := {} if {
  not input.trace_context
}

# Collect waiver overrides applied across all evaluated policies.
# Each entry merges the waiver metadata with a "policy" field identifying its source.
waivers_applied := [object.union(w, {"policy": p}) |
  some p
  w := policies[p].waiver_applied
]

# Final decision structure
decision := {
  "decision": decision_value,
  "reasons": all_reasons,
  "waivers_applied": waivers_applied,
  "tenant_id": tenant_id_value,
  "policy_version": "v1.0.0",
  "timestamp": time.now_ns(),
  "trace_context": trace_context
}

decision_value := "allow" if {
  allow
}

decision_value := "deny" if {
  not allow
}
