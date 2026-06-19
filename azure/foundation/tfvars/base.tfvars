# =============================================================================
# Foundation Module - Shared tfvars (all environment types)
# =============================================================================
# Core identity/handover variables are passed via -var by the workflow.

enable_workload_identity          = true
enable_container_insights         = true
enable_key_vault_secrets_provider = true
enable_azure_policy               = true
enable_application_gateway        = true
enable_file_share                 = true
network_policy                    = "calico"
publish_handover_outputs          = true
