# =============================================================================
# Aurora PostgreSQL Variables
# =============================================================================

# =============================================================================
# AWS Provider Configuration
# =============================================================================

variable "aws_region" {
  description = "AWS region for resources"
  type        = string
  default     = "us-east-1"
}

# =============================================================================
# Environment Configuration (SSM-based)
# =============================================================================

variable "environment_name" {
  description = "Environment name used for SSM parameter paths and resource naming (e.g., devops18, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, staging, production)"
  type        = string
  default     = "sandbox"
}

# Client Configuration
variable "client_id" {
  description = "Client identifier (e.g., devops18, pesb01)"
  type        = string
}

variable "product" {
  description = "Product name for resource tagging (e.g., common, tools, connectors)"
  type        = string
  default     = "common"
}

variable "owner" {
  description = "Owner team for resource tagging (e.g., SRE, PE)"
  type        = string
  default     = "SRE"
}

variable "managed_by" {
  description = "Team managing this infrastructure (optional, defaults to 'SRE IAC DevOps')"
  type        = string
  default     = "SRE IAC DevOps"
}

variable "airid" {
  description = "Accenture AIR ID for cost allocation tagging"
  type        = string
  default     = "312826"
}

# Project Configuration
variable "project_name" {
  description = "Project name used for resource naming"
  type        = string
  default     = "riai"
}

# =============================================================================
# Network Configuration
# =============================================================================

variable "vpn_cidr" {
  description = "VPN CIDR block for security group rules (Hub VPN access)"
  type        = string
  default     = ""
}

# =============================================================================
# Aurora PostgreSQL Configuration
# =============================================================================

variable "engine_version" {
  description = "Aurora PostgreSQL engine version"
  type        = string
  default     = "15.4"
}

variable "instance_class" {
  description = "Instance class for Aurora instances (ignored if using serverless_v2)"
  type        = string
  default     = "db.r6g.medium"
}

variable "use_serverless_v2" {
  description = "Use Aurora Serverless v2 scaling instead of traditional instances"
  type        = bool
  default     = false
}

variable "serverless_v2_scaling_configuration" {
  description = "Aurora Serverless v2 scaling configuration"
  type = object({
    max_capacity = number
    min_capacity = number
  })
  default = {
    max_capacity = 1
    min_capacity = 0.5
  }
}

variable "database_name" {
  description = "Name of the database to create"
  type        = string
  default     = "postgres"
}

variable "master_username" {
  description = "Master username for the database"
  type        = string
  default     = "postgres"
}

variable "master_password" {
  description = "Master password for the database"
  type        = string
  sensitive   = true
}

# =============================================================================
# Backup and Maintenance Configuration
# =============================================================================

variable "backup_retention_period" {
  description = "Days to retain backups"
  type        = number
  default     = 7
}

variable "preferred_backup_window" {
  description = "Preferred backup window"
  type        = string
  default     = "03:00-04:00"
}

variable "preferred_maintenance_window" {
  description = "Preferred maintenance window"
  type        = string
  default     = "sun:04:00-sun:05:00"
}

# =============================================================================
# Security Configuration
# =============================================================================

variable "vpc_security_group_ids" {
  description = "List of VPC security group IDs"
  type        = list(string)
  default     = []
}

variable "deletion_protection" {
  description = "Enable deletion protection"
  type        = bool
  default     = true
}

# =============================================================================
# Snapshot Configuration
# =============================================================================

variable "apply_immediately" {
  description = "Apply changes immediately"
  type        = bool
  default     = false
}

variable "skip_final_snapshot" {
  description = "Whether to skip final snapshot"
  type        = bool
  default     = false
}

# =============================================================================
# Monitoring Configuration
# =============================================================================

variable "enabled_cloudwatch_logs_exports" {
  description = "List of log types to export to CloudWatch"
  type        = list(string)
  default     = ["postgresql"]
}

variable "monitoring_interval" {
  description = "Enhanced monitoring interval in seconds"
  type        = number
  default     = 60
}

variable "monitoring_role_arn" {
  description = "ARN for the IAM role for enhanced monitoring"
  type        = string
  default     = null
}

variable "performance_insights_enabled" {
  description = "Enable Performance Insights"
  type        = bool
  default     = true
}

variable "performance_insights_retention_period" {
  description = "Performance Insights retention period in days"
  type        = number
  default     = 7
}

# =============================================================================
# High Availability Configuration
# =============================================================================

variable "create_reader_instance" {
  description = "Whether to create a reader replica for HA failover (~30s failover vs minutes without)"
  type        = bool
  default     = true
}
