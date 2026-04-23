# =============================================================================
# OpenViking Development Environment Configuration
# =============================================================================
# Configuration for development environments.
# Similar to sandbox with minimal resources for development workflows.
# =============================================================================

# Replica Configuration - Single replica for development
replica_count = 1

# Resource Configuration - Minimal for development
cpu_request    = "250m"
cpu_limit      = "1"
memory_request = "512Mi"
memory_limit   = "2Gi"

# Persistence - Standard for development
persistence_size = "20Gi"
