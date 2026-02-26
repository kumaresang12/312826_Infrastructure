package authz.v1.identity.tenant

import rego.v1

# Central tenant isolation policy - IMMUTABLE
# Ensures requests are made within a valid tenant context

default result := {
  "allow": false,
  "reasons": []
}

# Deny if tenant_id is missing
result := {
  "allow": false,
  "reasons": [reason]
} if {
  not input.tenant_id
  reason := {
    "code": "TENANT_ID_REQUIRED",
    "message": "Tenant ID is required for all requests",
    "source": "central.tenant",
    "severity": "critical"
  }
}

# Deny if tenant does not exist in data
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.tenant_id
  not tenant_exists
  reason := {
    "code": "TENANT_NOT_FOUND",
    "message": sprintf("Tenant '%s' does not exist", [input.tenant_id]),
    "source": "central.tenant",
    "severity": "critical"
  }
}

# Allow if tenant exists
result := {
  "allow": true,
  "reasons": []
} if {
  input.tenant_id
  tenant_exists
}

# Helper: Check if tenant exists in data
tenant_exists if {
  data.data.v1.tenants[input.tenant_id]
}
