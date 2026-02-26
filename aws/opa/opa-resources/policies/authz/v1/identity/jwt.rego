package authz.v1.identity.jwt

import rego.v1

default result := {
  "allow": false,
  "reasons": [{
    "code": "DEFAULT_DENY",
    "message": "JWT validation failed - no rule matched",
    "source": "jwt_validation"
  }]
}

# Derive product from JWT (aud preferred, fallback to azp)
derived_product := product if {
  input.tenant_id
  input.jwt
  product_mapping := data.data.v1.tenants[input.tenant_id].product_rules.product_mapping
  
  # Try to derive from aud first (if it exists and is not empty)
  input.jwt.aud
  input.jwt.aud != ""
  product := product_mapping[input.jwt.aud]
}

derived_product := product if {
  input.tenant_id
  input.jwt
  product_mapping := data.data.v1.tenants[input.tenant_id].product_rules.product_mapping
  
  # Fallback to azp if aud is missing or empty
  not input.jwt.aud
  product := product_mapping[input.jwt.azp]
}

derived_product := product if {
  input.tenant_id
  input.jwt
  product_mapping := data.data.v1.tenants[input.tenant_id].product_rules.product_mapping
  
  # Fallback to azp if aud is empty string
  input.jwt.aud == ""
  product := product_mapping[input.jwt.azp]
}

# Allow if no API or GraphQL specified
result := {
  "allow": true,
  "reasons": []
} if {
  not input.api
  not input.graphql
}

# Deny if JWT is missing for API requests
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.api
  not input.jwt
  reason := {
    "code": "JWT_REQUIRED",
    "message": "JWT claims required for API access",
    "source": "jwt_validation"
  }
}

# Deny if JWT is missing for GraphQL requests
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.graphql
  not input.jwt
  reason := {
    "code": "JWT_REQUIRED",
    "message": "JWT claims required for GraphQL access",
    "source": "jwt_validation"
  }
}

# Deny if azp is missing
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.api
  input.jwt
  not input.jwt.azp
  reason := {
    "code": "AZP_REQUIRED",
    "message": "JWT must contain 'azp' claim",
    "source": "jwt_validation"
  }
}

result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.graphql
  input.jwt
  not input.jwt.azp
  reason := {
    "code": "AZP_REQUIRED",
    "message": "JWT must contain 'azp' claim",
    "source": "jwt_validation"
  }
}

# Allow if azp (and optionally aud) combination is valid for API requests
result := {
  "allow": true,
  "reasons": []
} if {
  input.api
  input.tenant_id
  input.jwt.azp
  azp_aud_combination_valid
}

# Allow if azp (and optionally aud) combination is valid for GraphQL requests
result := {
  "allow": true,
  "reasons": []
} if {
  input.graphql
  input.tenant_id
  input.jwt.azp
  azp_aud_combination_valid
}

# Deny if azp and aud combination is invalid for API requests
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.api
  input.tenant_id
  input.jwt.azp
  not azp_aud_combination_valid
  reason := {
    "code": "INVALID_AZP_AUD_COMBINATION",
    "message": sprintf(
      "Client '%s' is not authorized for product '%s' in tenant '%s' with the provided audience",
      [input.jwt.azp, derived_product, input.tenant_id]
    ),
    "source": "jwt_validation",
    "jwt_claim": "azp+aud"
  }
}

# Deny if azp and aud combination is invalid for GraphQL requests
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.graphql
  input.tenant_id
  input.jwt.azp
  not azp_aud_combination_valid
  reason := {
    "code": "INVALID_AZP_AUD_COMBINATION",
    "message": sprintf(
      "Client '%s' is not authorized for product '%s' in tenant '%s' with the provided audience",
      [input.jwt.azp, derived_product, input.tenant_id]
    ),
    "source": "jwt_validation",
    "jwt_claim": "azp+aud"
  }
}

# Helper: Check if azp+aud combination is valid for this tenant + product
azp_aud_combination_valid if {
  derived_product
  product_data := data.data.v1.tenants[input.tenant_id].product_rules[derived_product]
  
  # Find the client configuration by name
  some client in product_data.associated_clients
  client.name == input.jwt.azp
  
  # Handle "null" case - audience can be empty or not exist
  "null" in client.allowed_audience
  not input.jwt.aud
}

azp_aud_combination_valid if {
  derived_product
  product_data := data.data.v1.tenants[input.tenant_id].product_rules[derived_product]
  
  # Find the client configuration by name
  some client in product_data.associated_clients
  client.name == input.jwt.azp
  
  # Check if audience matches one of the allowed values (excluding "null")
  input.jwt.aud
  input.jwt.aud == client.allowed_audience[_]
  input.jwt.aud != "null"
}
