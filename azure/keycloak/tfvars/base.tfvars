# =============================================================================
# Keycloak Module - Shared tfvars (all environment types)
# =============================================================================
# Core identity/handover variables (environment_name, location, subscription_id,
# client_id, product, owner, key_vault_name, key_vault_resource_group_name,
# managed_by) are passed via -var by the workflow. App-specific values that vary
# per deployment (client_alias, domain_name, smtp_*, oidc_* ) and all secrets
# are passed via additional-vars / TF_VAR_* in the workflow.

keycloak_namespace    = "keycloak"
keycloak_service_port = 8080
keycloak_replicas     = 1

# Read coordinates from the shared handover Key Vault.
read_aks_from_key_vault = true
use_postgres_kv         = true

# AKS data-plane access: admin (client-cert) kubeconfig works while the
# foundation cluster keeps local accounts enabled. Set false to use kubelogin.
aks_use_admin_config = true

# AGIC ingress on the Application Gateway (replaces the AWS ALB integration).
enable_ingress = true

# Publish keycloak handover (endpoint, URLs, realm, OIDC) to the Key Vault.
publish_handover_outputs = true

enable_https = true
