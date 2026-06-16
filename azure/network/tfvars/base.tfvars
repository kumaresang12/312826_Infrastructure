# =============================================================================
# Network Module - Shared tfvars (all environment types)
# =============================================================================
# Core identity/handover variables (subscription_id, location, environment_name,
# client_id, product, owner) are passed via -var by the deployment workflow.
# vnet_block is environment-specific and is passed via -var from VNET_BLOCK.
# This file holds only the values common to every profile.

enable_nat_gateway       = true
publish_handover_outputs = true

# Hub-Spoke peering: off by default pending hub design confirmation.
enable_hub_peering = false
