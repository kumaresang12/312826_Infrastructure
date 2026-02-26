package authz.v1.access.api

import data.authz.v1.identity.jwt
import rego.v1

default result := {
	"allow": false,
	"reasons": []
}

# Allow if no API specified (not our concern)
result := {
	"allow": true,
	"reasons": []
} if {
	not input.api
}

# Deny if API specified but URI missing
result := {
	"allow": false,
	"reasons": [reason]
} if {
	input.api
	not input.api.uri
	reason := {
		"code": "MISSING_API_URI",
		"message": "API URI is required",
		"source": "api_access"
	}
}

# Deny if API specified but action missing
result := {
	"allow": false,
	"reasons": [reason]
} if {
	input.api
	input.api.uri
	not input.api.action
	reason := {
		"code": "MISSING_API_ACTION",
		"message": "HTTP action is required for API requests",
		"source": "api_access"
	}
}

# Deny if API request has no identity roles
result := {
	"allow": false,
	"reasons": [reason],
} if {
	input.api
	input.api.uri
	input.api.action
	not has_roles
	reason := {
		"code": "MISSING_IDENTITY_ROLES",
		"message": "At least one identity role is required for API access",
		"source": "api_access",
	}
}

# Check REST API access
result := {
	"allow": true,
	"reasons": []
} if {
	input.api
	input.api.uri
	input.api.action
	has_roles
	input.tenant_id
	some role in input.identity.roles
	api_and_action_allowed_by_role(role)
}

# Deny if API specified but no role grants access
result := {
	"allow": false,
	"reasons": [reason]
} if {
	input.api
	input.api.uri
	input.api.action
	has_roles
	not api_access_granted
	reason := {
		"code": "API_ACCESS_DENIED",
		"message": sprintf(
			"No role grants access to '%s %s'",
			[input.api.action, input.api.uri]
		),
		"source": "api_access",
		"api": input.api.uri,
		"action": input.api.action
	}
}

# Helper: Check if role grants REST API and action access
api_and_action_allowed_by_role(role) if {
	# Check product-specific role definition
	product_apis := data.data.v1.tenants[input.tenant_id].product_rules[jwt.derived_product].roles[role].apis
	some pattern, methods in product_apis
	api_matches_pattern(input.api.uri, pattern)
	input.api.action == methods[_]
}

# Helper: Check if any API access is granted
api_access_granted if {
	input.api
	some role in input.identity.roles
	api_and_action_allowed_by_role(role)
}

has_roles if {
	input.identity.roles
	count(input.identity.roles) > 0
}

# Helper: Match API path against pattern with wildcard support
api_matches_pattern(api, pattern) if {
	# Exact match
	api == pattern
}

api_matches_pattern(api, pattern) if {
	# Wildcard match: /api/v1/documents/* matches /api/v1/documents/create
	endswith(pattern, "/*")
	prefix := trim_suffix(pattern, "/*")
	startswith(api, concat("", [prefix, "/"]))
}
