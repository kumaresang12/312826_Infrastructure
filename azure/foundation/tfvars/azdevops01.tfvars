# =============================================================================
# Foundation Module - azdevops01 environment override
# =============================================================================
# Loaded automatically by the deployment workflow AFTER base.tfvars and
# sandbox.tfvars (see .github/actions/azure-opentofu-plan). Holds only the
# environment-specific overrides for azdevops01.
#
# Region note: azdevops01 deploys to eastus2, which supports AKS availability
# zones 1 and 3 only (zone 2 is NOT available for AKS in this region). The
# default ["1","2","3"] triggers AvailabilityZoneNotSupported, so pin to 1/3.
#
# The Application Gateway is left at the default zones ["1","2","3"]: App
# Gateway DOES support zone 2 in eastus2 (it already provisioned successfully),
# and zone changes force a destroy/recreate — no need to churn a working resource.
# =============================================================================

node_pool_zones = ["1", "3"]

# -----------------------------------------------------------------------------
# Backend end-to-end TLS (azure-362)
# -----------------------------------------------------------------------------
# Generate the self-signed backend cert, install it as a Trusted Root Certificate
# on the gateway, and publish it to Key Vault. Deploy foundation FIRST (publishes
# the cert), then keycloak + temporal TOGETHER (azure-362 is all-or-nothing).
app_gateway_enable_backend_https = true


