# =============================================================================
# Aurora PostgreSQL Test Environment Configuration
# =============================================================================
# Configuration for test/QA environments.
# Similar to sandbox with settings optimized for testing workflows.
# =============================================================================

# Environment type
environment_type = "test"

# =============================================================================
# Aurora Configuration - Minimal for test
# =============================================================================

engine_version  = "16.11"
instance_class  = "db.t4g.medium"

# Security and snapshot settings - relaxed for test
deletion_protection                   = false
skip_final_snapshot                   = true
apply_immediately                     = true
monitoring_interval                   = 60
performance_insights_enabled          = true
performance_insights_retention_period = 7

# Serverless v2 - disabled for test (use fixed instance instead)
use_serverless_v2 = false
