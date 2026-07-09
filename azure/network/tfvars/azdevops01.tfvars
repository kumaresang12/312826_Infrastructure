# =============================================================================
# Network Module - azdevops01 environment override
# =============================================================================
# Loaded automatically by the deployment workflow AFTER base.tfvars and
# sandbox.tfvars (see .github/actions/azure-opentofu-plan). Holds only the
# environment-specific subnet sizing for the 10.20.0.0/16 VNet.
#
# vnet_block itself is supplied by the workflow from the VNET_BLOCK environment
# variable (10.20.0.0/16), so it is not repeated here.
#
# Layout (Azure CNI dynamic IP allocation): AKS holds node NICs only, PODS holds
# every pod IP, so PODS is large; AKS is sized /20 for comfortable node/NIC
# headroom.
#   AKS     10.20.0.0/20    ( 4,091 usable)  node NICs
#   GATEWAY 10.20.16.0/24   (   251 usable)  Application Gateway
#   DB      10.20.17.0/24   (   251 usable)  PostgreSQL Flexible (delegated)
#   PODS    10.20.128.0/17  (32,763 usable)  pod IPs
# Free gap 10.20.18.0 - 10.20.127.255 reserved for future subnets.
# =============================================================================

aks_subnet_prefix     = "10.20.0.0/20"
gateway_subnet_prefix = "10.20.16.0/24"
db_subnet_prefix      = "10.20.17.0/24"
pods_subnet_prefix    = "10.20.128.0/17"
