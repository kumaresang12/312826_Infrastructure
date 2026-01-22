# =============================================================================
# Aurora PostgreSQL Production Environment Configuration
# =============================================================================
# High availability configuration with proper resource allocation.
# Prioritizes reliability and performance.
# =============================================================================

# Environment type
environment_type = "production"

# =============================================================================
# Aurora Configuration - Production sizing
# =============================================================================

engine_version  = "16.6"
instance_class  = "db.r6g.large"

# Security and snapshot settings - strict for production
deletion_protection                   = true
skip_final_snapshot                   = false
apply_immediately                     = false
monitoring_interval                   = 60
performance_insights_enabled          = true
performance_insights_retention_period = 31

# Serverless v2 - optional for production
use_serverless_v2 = false
serverless_v2_scaling_configuration = {
  max_capacity = 4.0
  min_capacity = 1.0
}
