# =============================================================================
# OpenViking Production Environment Configuration
# =============================================================================
# Configuration for production environments.
# Higher resources and ALB integration enabled.
# =============================================================================

# Replica Configuration - Single replica (RocksDB requires single writer)
replica_count = 1

# Resource Configuration - Production-grade
cpu_request    = "1"
cpu_limit      = "4"
memory_request = "4Gi"
memory_limit   = "16Gi"

# Persistence - Production-sized
persistence_size = "100Gi"

# ALB Integration - Enabled for production
enable_alb_integration = true
