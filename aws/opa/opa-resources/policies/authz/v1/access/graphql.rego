package authz.v1.access.graphql
# Import
import rego.v1
import data.authz.v1.identity.jwt

default result := {
	"allow": false,
	"reasons": []
}

# Allow if no GraphQL specified (not our concern)
result := {
	"allow": true,
	"reasons": []
} if {
	not input.graphql
}

# Deny if GraphQL specified but type missing
result := {
	"allow": false,
	"reasons": [reason]
} if {
	input.graphql
	not input.graphql.type
	reason := {
		"code": "MISSING_GRAPHQL_TYPE",
		"message": "GraphQL type (query/mutation/subscription) is required",
		"source": "graphql_access"
	}
}

# Deny if GraphQL specified but operation missing
result := {
	"allow": false,
	"reasons": [reason]
} if {
	input.graphql
	not input.graphql.operation
	reason := {
		"code": "MISSING_GRAPHQL_OPERATION",
		"message": "GraphQL operation name is required",
		"source": "graphql_access",
	}
}

# Deny if GraphQL request has no identity roles
result := {
	"allow": false,
	"reasons": [reason],
} if {
	input.graphql
	input.graphql.type
	input.graphql.operation
	not has_roles
	reason := {
		"code": "MISSING_IDENTITY_ROLES",
		"message": "At least one identity role is required for GraphQL access",
		"source": "graphql_access",
	}
}

# Check GraphQL access
result := {
	"allow": true,
	"reasons": []
} if {
	input.graphql
	input.graphql.type
	input.graphql.operation
	has_roles
	input.tenant_id
	some role in input.identity.roles
	graphql_operation_allowed_by_role(role)
}

# Deny if GraphQL specified but no role grants access
result := {
	"allow": false,
	"reasons": [reason]
} if {
	input.graphql
	input.graphql.type
	input.graphql.operation
	has_roles
	not graphql_access_granted
	reason := {
		"code": "GRAPHQL_ACCESS_DENIED",
		"message": sprintf(
			"No role grants access to GraphQL %s '%s'",
			[input.graphql.type, input.graphql.operation]
		),
		"source": "graphql_access",
		"graphql_type": input.graphql.type,
		"graphql_operation": input.graphql.operation
	}
}

# Helper: Check if role grants GraphQL operation access
graphql_operation_allowed_by_role(role) if {
	# Check product-specific role definition
	product_graphql := data.data.v1.tenants[input.tenant_id].product_rules[jwt.derived_product].roles[role].graphql
	operations := product_graphql[input.graphql.type]
	input.graphql.operation == operations[_]
}

# Helper: Check if any GraphQL access is granted
graphql_access_granted if {
	input.graphql
	some role in input.identity.roles
	graphql_operation_allowed_by_role(role)
}

has_roles if {
	input.identity.roles
	count(input.identity.roles) > 0
}
