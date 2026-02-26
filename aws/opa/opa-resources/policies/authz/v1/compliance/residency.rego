package authz.v1.compliance.residency

import rego.v1

default result := {
  "allow": true,
  "reasons": []
}

# Allow if no API specified (not an API request)
result := {
  "allow": true,
  "reasons": []
} if {
  not input.api
}

# Deny cross-region data movement for restricted classification
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.api
  input.classification_context.data_class == "restricted"
  input.resource.target_region
  input.resource.target_region != input.region
  reason := {
    "code": "CROSS_REGION_RESTRICTED",
    "message": "Cross-region data movement of restricted classification is not allowed",
    "source": "residency",
    "classification": "restricted"
  }
}

# Check cross-region for confidential - depends on tenant config
result := {
  "allow": false,
  "reasons": [reason]
} if {
  input.api
  input.classification_context.data_class == "confidential"
  input.resource.target_region
  input.resource.target_region != input.region
  not cross_region_allowed_for_confidential
  reason := {
    "code": "CROSS_REGION_NOT_ALLOWED",
    "message": sprintf(
      "Cross-region data movement to '%s' not allowed for confidential data",
      [input.resource.target_region]
    ),
    "source": "residency",
    "classification": "confidential"
  }
}

# Helper: Check if cross-region is allowed for confidential data
cross_region_allowed_for_confidential if {
  region_config := data.data.v1.tenants[input.tenant_id].region_rules[input.region].data_residency.confidential
  region_config.allow_cross_region == true
  # Check if target region is in allowed list
  allowed_regions := region_config.allowed_regions
  input.resource.target_region == allowed_regions[_]
}

cross_region_allowed_for_confidential if {
  region_config := data.data.v1.tenants[input.tenant_id].region_rules[input.region].data_residency.confidential
  # Wildcard means all regions allowed
  region_config.allowed_regions[_] == "*"
}
