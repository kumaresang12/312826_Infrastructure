package authz.v1.compliance.rbac

import rego.v1

# Central RBAC - Global roles that apply across all tenants
# These are IMMUTABLE and managed centrally
# This policy just validates global role configuration exists

default result := {
	"allow": true,
	"reasons": []
}

# Deny API/GraphQL requests that have no roles in identity context
result := {
	"allow": false,
	"reasons": [reason],
} if {
	request_requires_roles
	not has_roles
	reason := {
		"code": "RBAC_ROLES_REQUIRED",
		"message": "RBAC requires at least one identity role",
		"source": "rbac",
	}
}

request_requires_roles if {
	input.api
}

request_requires_roles if {
	input.graphql
}

has_roles if {
	input.identity.roles
	count(input.identity.roles) > 0
}
