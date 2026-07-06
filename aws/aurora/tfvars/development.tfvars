# =============================================================================
# Aurora PostgreSQL Development Environment Configuration
# =============================================================================
# Configuration for development environments.
# Similar to sandbox with relaxed settings for development workflows.
# =============================================================================

# Environment type
environment_type = "development"

# =============================================================================
# Aurora Configuration - Minimal for development
# =============================================================================

engine_version  = "16.11"
instance_class  = "db.t4g.medium"

# Security and snapshot settings - relaxed for development
deletion_protection                   = false
skip_final_snapshot                   = true
apply_immediately                     = true
monitoring_interval                   = 60
performance_insights_enabled          = true
performance_insights_retention_period = 7

# Serverless v2 - disabled for development (use fixed instance instead)
use_serverless_v2 = false
