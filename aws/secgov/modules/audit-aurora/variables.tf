# =============================================================================
# Audit Sub-Module Variables
# =============================================================================

variable "environment_name" {
  description = "Environment name (e.g., devops03, prod01)"
  type        = string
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
  description = "Database username for audit service"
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

variable "aurora_endpoint" {
  description = "Aurora PostgreSQL endpoint"
  type        = string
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
  description = "Flyway baseline version. Migrations up to and including this version are skipped. Set to 0 to run all migrations."
  type        = number
  default     = 0
}

# =============================================================================
# Tagging
# =============================================================================

variable "tags" {
  description = "Tags to apply to resources"
  type        = map(string)
  default     = {}
}

# ==============================================================================
# Audit Schema Configuration
# ==============================================================================
variable "audit_db_schema" {
  description = "Schema to use for audit tables"
  type        = string
  default     = "secgov_audit"
}
