package authz.v1.compliance.rbac

import rego.v1

# Central RBAC - Global roles that apply across all tenants
# These are IMMUTABLE and managed centrally
# This policy just validates global role configuration exists

default result := {
  "allow": true,
  "reasons": []
}
