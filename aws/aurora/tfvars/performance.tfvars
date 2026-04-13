# =============================================================================
# Aurora PostgreSQL Performance Environment Configuration
# =============================================================================
# Configuration for performance/load testing environments.
# Similar to production with high availability and proper resource allocation.
# =============================================================================

# Environment type
environment_type = "performance"

# =============================================================================
# Aurora Configuration - Production sizing for performance testing
# =============================================================================

engine_version  = "16.6"
instance_class  = "db.r6g.2xlarge"

# Security and snapshot settings - strict for performance
deletion_protection                   = true
skip_final_snapshot                   = false
apply_immediately                     = false
monitoring_interval                   = 60
performance_insights_enabled          = true
performance_insights_retention_period = 31

# Serverless v2 - optional for performance
use_serverless_v2 = false
serverless_v2_scaling_configuration = {
  max_capacity = 4.0
  min_capacity = 1.0
}
