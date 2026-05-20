# =============================================================================
# Aurora PostgreSQL Performance Environment Configuration
# =============================================================================
# Configuration for performance environments.
# Pre-production configuration nearby production settings.
# =============================================================================

# Environment type
environment_type = "performance"

# =============================================================================
# Aurora Configuration - Production sizing for performance testing
# =============================================================================

engine_version  = "16.11"
instance_class  = "db.r6g.2xlarge"

# Security and snapshot settings - for performance
deletion_protection                   = false
skip_final_snapshot                   = true
apply_immediately                     = true
monitoring_interval                   = 60
performance_insights_enabled          = true
performance_insights_retention_period = 7

# Serverless v2 - disabled for performance (use fixed instance instead)
use_serverless_v2 = false
