# =============================================================================
# Aurora PostgreSQL Production Environment Configuration
# =============================================================================
# Configuration for production environments.
# =============================================================================

# Environment type
environment_type = "production"

# =============================================================================
# Aurora Configuration - Production sizing for performance testing
# =============================================================================

engine_version  = "16.11"
instance_class  = "db.r6g.2xlarge"

# Security and snapshot settings - for production
deletion_protection                   = false
skip_final_snapshot                   = true
apply_immediately                     = true
monitoring_interval                   = 60
performance_insights_enabled          = true
performance_insights_retention_period = 7

# Serverless v2 - disabled for performance (use fixed instance instead)
use_serverless_v2 = false
