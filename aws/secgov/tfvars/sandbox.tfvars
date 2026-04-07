# =============================================================================
# SecGov Sandbox Environment Configuration
# =============================================================================

environment_type = "sandbox"

# Set to true for a clean environment where the namespace does not yet exist.
# Set to false if the security-api namespace already exists in the cluster
# (e.g., created by another module or a previous deployment)
create_namespace = true

# Enable Keycloak realm configuration for the Evidence API.
# Reads the active realm name and OIDC endpoints written by the Keycloak pipeline
# and re-publishes them under the secgov SSM prefix.
# Requires: ot_keycloak_aws_deployment must have been applied with
# keycloak_realm_name = "tenant_a" before running this module.
enable_keycloak_config = true
