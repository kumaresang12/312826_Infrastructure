# =============================================================================
# AWS Configuration
# =============================================================================

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment_name" {
  description = "Environment name used for SSM parameter paths (e.g., devops03, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, staging, production)"
  type        = string
  default     = "sandbox"
}

# =============================================================================
# Audit Configuration
# =============================================================================

variable "audit_namespace" {
  description = "Kubernetes namespace for Audit"
  type        = string
  default     = "audit"
}

variable "audit_database_name" {
  description = "Name of the audit database to create"
  type        = string
  default     = "audit"
}

variable "audit_db_user" {
  description = "Database username for audit service (auto-generated if not provided)"
  type        = string
  default     = "audit_user"
}

variable "audit_db_password" {
  description = "Database password for audit service (auto-generated if not provided)"
  type        = string
  default     = ""
  sensitive   = true
}

# =============================================================================
# Aurora/PostgreSQL Configuration
# =============================================================================

variable "use_aurora_ssm" {
  description = "Whether to read Aurora endpoint from SSM Parameter Store"
  type        = bool
  default     = true
}

variable "aurora_endpoint" {
  description = "Aurora PostgreSQL endpoint (only used if use_aurora_ssm is false)"
  type        = string
  default     = ""
}

variable "postgresql_admin_user" {
  description = "PostgreSQL admin user for creating database and users"
  type        = string
  default     = "admincoe"
}

variable "postgresql_admin_password" {
  description = "PostgreSQL admin password"
  type        = string
  sensitive   = true
}

variable "postgresql_port" {
  description = "PostgreSQL port"
  type        = number
  default     = 5432
}

variable "postgresql_ssl_mode" {
  description = "PostgreSQL SSL mode (disable, require, verify-ca, verify-full)"
  type        = string
  default     = "require"
}

# =============================================================================
# Database Init Job Configuration
# =============================================================================

variable "db_init_image" {
  description = "Docker image for database initialization (psql client for DB/user setup)"
  type        = string
  default     = "postgres:15-alpine"
}

variable "flyway_image" {
  description = "Docker image for Flyway schema migrations"
  type        = string
  default     = "flyway/flyway:11-alpine"
}

variable "db_init_job_ttl_seconds" {
  description = "Time to live for completed jobs (in seconds)"
  type        = number
  default     = 300
}

variable "flyway_baseline_version" {
  description = "Flyway baseline version. Migrations up to and including this version are skipped. Set to 0 to run all migrations (default). Override per-run via -var='flyway_baseline_version=3'"
  type        = number
  default     = 0
}

# =============================================================================
# Tagging Configuration
# =============================================================================

variable "client_id" {
  description = "Client identifier (e.g., devops03, pesb01)"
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

variable "tags" {
  description = "Additional tags to apply to resources (merged with common_tags)"
  type        = map(string)
  default     = {}
}
