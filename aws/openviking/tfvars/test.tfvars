# =============================================================================
# OpenViking Test Environment Configuration
# =============================================================================
# Configuration for test environments.
# Moderate resources for testing workflows.
# =============================================================================

# Replica Configuration - Single replica for test
replica_count = 1

# Resource Configuration - Moderate for testing
cpu_request    = "500m"
cpu_limit      = "2"
memory_request = "1Gi"
memory_limit   = "4Gi"

# Persistence - Standard for testing
persistence_size = "20Gi"
