# =============================================================================
# Network Module - sandbox profile
# =============================================================================
environment_type = "sandbox"

# Single-zone NAT (let Azure place it) and no flow logs for cost in sandbox.
nat_gateway_zones = []
enable_flow_logs  = false
