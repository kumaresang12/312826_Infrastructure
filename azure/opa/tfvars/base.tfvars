# =============================================================================
# OPA Module - Shared tfvars (all environment types)
# =============================================================================
# Core identity/handover variables (environment_name, location, subscription_id,
# client_id, product, owner, key_vault_name, key_vault_resource_group_name,
# managed_by, domain_name) are passed via -var by the workflow.

opa_namespace = "opa"

# Read AKS coordinates from the shared handover Key Vault.
read_aks_from_key_vault = true
aks_use_admin_config    = true

# Object storage: create a dedicated Storage Account + container for the bundle.
create_storage_account = true
storage_container_name = "opa"

# Publish opa handover (namespace, endpoint, bearer token) to the Key Vault.
publish_handover_outputs = true

enable_https = true
