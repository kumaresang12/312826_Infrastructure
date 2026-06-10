# =============================================================================
# Network Module - production profile
# =============================================================================
environment_type = "production"

# Zone-pinned NAT public IP and VNet flow logs enabled for production.
nat_gateway_zones = ["1"]
enable_flow_logs  = true
