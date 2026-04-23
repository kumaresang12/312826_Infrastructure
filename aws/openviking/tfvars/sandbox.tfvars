# =============================================================================
# OpenViking Sandbox/Development Environment Configuration
# =============================================================================
# Minimal resources for development and testing.
# Prioritizes cost savings over high availability.
# =============================================================================

# Replica Configuration - Single replica for sandbox
replica_count = 1

# Resource Configuration - Minimal for sandbox
cpu_request    = "250m"
cpu_limit      = "1"
memory_request = "512Mi"
memory_limit   = "2Gi"

# Persistence - Smaller for sandbox
persistence_size = "10Gi"
