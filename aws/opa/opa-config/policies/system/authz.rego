package system.authz

import rego.v1

# Single shared token - all token holders are considered approved.
# Per-service identity differentiation deferred to future iteration.
default allow := false

# Allow health endpoints without authentication (K8s probes)
allow if {
    input.path == ["health"]
}

allow if {
    startswith(input.path[0], "health")
}

# Allow any authenticated caller (valid bearer token)
allow if {
    input.identity != ""
}
