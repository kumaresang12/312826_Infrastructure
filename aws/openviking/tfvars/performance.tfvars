# =============================================================================
# OpenViking Performance Environment Configuration
# =============================================================================
# Configuration for performance testing environments.
# Higher resources for performance testing scenarios.
# =============================================================================

# Replica Configuration - Single replica (RocksDB requires single writer)
replica_count = 1

# Resource Configuration - Higher for performance testing
cpu_request    = "1"
cpu_limit      = "4"
memory_request = "2Gi"
memory_limit   = "8Gi"

# Persistence - Larger for performance testing
persistence_size = "50Gi"
