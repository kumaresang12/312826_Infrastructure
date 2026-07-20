# =============================================================================
# Aurora PostgreSQL Sandbox/Development Environment Configuration
# =============================================================================
# Minimal resources for development and testing.
# Prioritizes cost savings over high availability.
# =============================================================================

# Environment type
environment_type = "sandbox"

# =============================================================================
# Aurora Configuration - Minimal for sandbox
# =============================================================================

engine_version  = "16.11"
instance_class  = "db.t4g.medium"

# Security and snapshot settings - relaxed for sandbox
deletion_protection                   = false
skip_final_snapshot                   = true
apply_immediately                     = true
monitoring_interval                   = 60
performance_insights_enabled          = true
performance_insights_retention_period = 7

# Serverless v2 - disabled for sandbox (use fixed instance instead)
use_serverless_v2 = false

# High Availability - disabled for sandbox to save cost
create_reader_instance = false
