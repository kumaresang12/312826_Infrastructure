# Rate Limiting Policy
# Implements basic rate limiting checks for API requests
# Denies requests that exceed configured rate limits

package authz.v1.central.rate_limit

import future.keywords.if
import future.keywords.in

# Default allow - rate limits are opt-in per endpoint
default allow := true

# Deny if user exceeds rate limit for the endpoint
allow := false if {
	rate_limit_exceeded
}

# Check if rate limit is exceeded
rate_limit_exceeded if {
	# Get the rate limit config for this path
	limit_config := get_rate_limit_config

	# Check if current request count exceeds the limit
	input.request.count > limit_config.max_requests
}

# Get rate limit configuration for the current path
get_rate_limit_config := config if {
	# First try tenant-specific rate limits
	config := data.v1.tenants[input.tenant_id].rate_limits[input.path]
}

get_rate_limit_config := config if {
	# Fallback to central rate limits
	not data.v1.tenants[input.tenant_id].rate_limits[input.path]
	config := data.v1.central.rate_limits[input.path]
}

get_rate_limit_config := {"max_requests": 1000, "window": "1m"} if {
	# Default rate limit if no config found
	not data.v1.tenants[input.tenant_id].rate_limits[input.path]
	not data.v1.central.rate_limits[input.path]
}

# Check if user is exempted from rate limits (e.g., admins)
is_exempt if {
	some role in input.user.roles
	role == "admin"
}

is_exempt if {
	some role in input.user.roles
	role == "service_account"
}

# Allow if user is exempt
allow if {
	is_exempt
}

# Denial reason
denial_reason := sprintf("Rate limit exceeded for %v. Limit: %v requests per %v", [
	input.path,
	get_rate_limit_config.max_requests,
	get_rate_limit_config.window,
]) if {
	rate_limit_exceeded
	not is_exempt
}

# Time window information
time_window := get_rate_limit_config.window if {
	get_rate_limit_config
}

time_window := "1m" if {
	not get_rate_limit_config
}
