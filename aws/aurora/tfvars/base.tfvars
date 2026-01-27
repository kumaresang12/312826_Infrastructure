# =============================================================================
# Aurora PostgreSQL Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
#
# Environment-specific settings come from GitHub environment variables:
#   - environment_name, aws_region, client_id, client_name
#
# Network configuration (VPC, subnets) is read from SSM Parameter Store,
# populated by the network pipeline.
# =============================================================================

# Project Configuration
project_name = "riai"

# =============================================================================
# Network Configuration
# =============================================================================

# VPN CIDR block for security group rules
vpn_cidr = "172.16.0.0/21"

# =============================================================================
# Aurora PostgreSQL Configuration
# =============================================================================

# Database configuration
database_name   = "postgres"
master_username = "admincoe"

# Backup and maintenance
backup_retention_period      = 7
preferred_backup_window      = "03:00-04:00"
preferred_maintenance_window = "sun:04:00-sun:05:00"

# Monitoring
monitoring_interval = 60

# CloudWatch Logs
enabled_cloudwatch_logs_exports = ["postgresql"]
