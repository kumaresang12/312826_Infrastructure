package authz.v1.identity.product

import rego.v1
import data.authz.v1.identity.jwt

default result := {
  "allow": false,
  "reasons": []
}

# Pass-through: product validation only applies to API and GraphQL requests.
# Agent-only requests perform their own client validation via agent.rego.
result := {
  "allow": true,
  "reasons": []
} if {
  not input.api
  not input.graphql
}

# Deny if product cannot be derived from JWT
result := {
  "allow": false,
  "reasons": [reason]
} if {
  requires_product_check
  not jwt.derived_product
  reason := {
    "code": "PRODUCT_DERIVATION_FAILED",
    "message": "Could not derive product from JWT claims (azp/aud not found in product mapping)",
    "source": "product_access"
  }
}

# Deny if product does not exist for tenant
result := {
  "allow": false,
  "reasons": [reason]
} if {
  requires_product_check
  jwt.derived_product
  not product_exists
  reason := {
    "code": "PRODUCT_NOT_FOUND",
    "message": sprintf("Product '%s' does not exist for tenant '%s'", [jwt.derived_product, input.tenant_id]),
    "source": "product_access"
  }
}

# Deny if product is disabled for tenant
result := {
  "allow": false,
  "reasons": [reason]
} if {
  requires_product_check
  jwt.derived_product
  product_exists
  not product_enabled
  reason := {
    "code": "PRODUCT_DISABLED",
    "message": sprintf("Product '%s' is not enabled for tenant '%s'", [jwt.derived_product, input.tenant_id]),
    "source": "product_access"
  }
}

# Allow if product exists and is enabled
result := {
  "allow": true,
  "reasons": []
} if {
  requires_product_check
  jwt.derived_product
  product_exists
  product_enabled
}

# Helper: Product check is required for API and GraphQL requests
requires_product_check if { input.api }
requires_product_check if { input.graphql }

# Helper: Check if product exists for tenant
product_exists if {
  data.data.v1.tenants[input.tenant_id].product_rules[jwt.derived_product]
}

# Helper: Check if product is enabled for tenant
product_enabled if {
  data.data.v1.tenants[input.tenant_id].product_rules[jwt.derived_product].enabled == true
}
