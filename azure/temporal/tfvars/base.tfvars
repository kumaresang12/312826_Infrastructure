# =============================================================================
# Temporal Module - Shared tfvars (all environment types)
# =============================================================================
# Core identity/handover variables (environment_name, location, subscription_id,
# client_id, product, owner, key_vault_name, key_vault_resource_group_name,
# managed_by) are passed via -var by the workflow. App-specific values that vary
# per deployment (domain_name) and all secrets are passed via additional-vars /
# TF_VAR_* in the workflow.

temporal_namespace    = "temporal"
temporal_release_name = "temporal"

# Read coordinates from the shared handover Key Vault.
read_aks_from_key_vault = true
use_postgres_kv         = true
use_keycloak_kv         = true

# AKS data-plane access: admin (client-cert) kubeconfig works while the
# foundation cluster keeps local accounts enabled. Set false to use kubelogin.
aks_use_admin_config = true

# PostgreSQL Configuration (Flexible Server enforces require_secure_transport).
postgresql_port        = "5432"
postgresql_user        = "admincoe"
postgresql_ssl_enabled = true

# Temporal service ports.
temporal_frontend_port = 7233
temporal_web_port      = 8080

# AGIC ingress on the Application Gateway (replaces the AWS ALB integration).
enable_ingress = true

# Publish temporal handover (namespace, endpoints, URLs) to the Key Vault.
publish_handover_outputs = true

enable_https = true
