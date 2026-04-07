# =============================================================================
# SecGov Development Environment Configuration
# =============================================================================

environment_type = "development"

# Set to true for a clean environment where the namespace does not yet exist.
# Set to false if the security-api namespace already exists in the cluster
# (e.g., created by another module or a previous deployment)
create_namespace = true

# Enable Keycloak realm configuration for the Evidence API.
# Cascaded from sandbox (devops17) after successful tenant_a testing.
# Requires: ot_keycloak_aws_deployment must have been applied with
# keycloak_realm_name = "tenant_a" before running this module.
enable_keycloak_config = true
