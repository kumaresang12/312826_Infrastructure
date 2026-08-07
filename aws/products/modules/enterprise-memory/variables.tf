# =============================================================================
# Variables for Enterprise Memory Submodule
# =============================================================================

variable "environment_name" {
  description = "Name of the environment (e.g., devops01, devops18, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Type of environment (sandbox, development, production)"
  type        = string
}

variable "aws_region" {
  description = "AWS region for deployment"
  type        = string
}

# -----------------------------------------------------------------------------
# Keycloak Configuration (passed from parent module)
# -----------------------------------------------------------------------------

variable "keycloak_realm_name" {
  description = "Keycloak realm name"
  type        = string
}

variable "keycloak_external_url" {
  description = "Keycloak external URL"
  type        = string
}

variable "keycloak_name_prefix" {
  description = "Prefix used for Enterprise Memory Keycloak role/group naming"
  type        = string
  default     = "312826-RIAI"
}

variable "keycloak_name_env_code" {
  description = "Environment code segment used in Enterprise Memory Keycloak role/group names"
  type        = string
  default     = "N"
}

variable "oidc_identity_provider_alias" {
  description = "Alias of external OIDC identity provider configured in Keycloak"
  type        = string
  default     = "accenture-oidc"
}

variable "oidc_identity_provider_mapper_sync_mode" {
  description = "Sync mode applied by Enterprise Memory identity provider mappers"
  type        = string
  default     = "FORCE"
}

variable "enable_oidc_role_mappers" {
  description = "Whether to create Enterprise Memory identity provider mappers"
  type        = bool
  default     = true
}

variable "keycloak_default_group_mode" {
  description = "Controls creation of new generic groups. 'restricted' creates them; 'permissive' skips them."
  type        = string
  default     = "restricted"
}

variable "enable_granular_env_access" {
  description = "Whether to create the authorized_idp data source lookup and new generic groups."
  type        = bool
  default     = false
}

variable "keycloak_client_id" {
  description = "Keycloak client ID for Enterprise Memory"
  type        = string
  default     = "enterprise-memory-web-core"
}

variable "keycloak_client_id_backend" {
  description = "Keycloak client ID for Enterprise Memory Backend"
  type        = string
  default     = "enterprise-memory-backend-core"
}

# -----------------------------------------------------------------------------
# URL Configuration
# -----------------------------------------------------------------------------

variable "domain_name" {
  description = "Base domain name"
  type        = string
  default     = ""
}

variable "enterprise_memory_path" {
  description = "URL path for Enterprise Memory"
  type        = string
  default     = "/riai/enterprise-memory"
}

variable "environment_base_url" {
  description = "Base URL for the environment (e.g., https://devops18.riai.rockwellautomation.com)"
  type        = string
  default     = ""
}

# =============================================================================
# Enterprise Memory Module Aurora Database Configuration
# =============================================================================

variable "enterprisememory_db_namespace" {
  description = "Kubernetes namespace for Enterprise Memory DB"
  type        = string
  default     = "enterprisememory-db"
}

variable "enterprisememory_databases" {
  description = <<-EOT
    Enterprise Memory databases to initialize. Key is a logical identifier;
    value defines database, user, schema, and optional password.

    Set url_safe_password = true for any database whose downstream consumer
    cannot handle URL-encoded characters in the connection string. When true,
    an auto-generated password will contain only [A-Za-z0-9_-]. Any explicit
    db_password supplied for such an entry must also stay inside that charset.
  EOT
  type = map(object({
    database_name     = string
    db_user           = string
    db_schema         = string
    db_password       = optional(string, "")
    url_safe_password = optional(bool, false)
  }))
  default = {}

  validation {
    condition     = alltrue([for db in values(var.enterprisememory_databases) : try(db.db_password, "") == "" || !strcontains(try(db.db_password, ""), "'")])
    error_message = "enterprisememory_databases db_password values must not contain single quotes."
  }

  validation {
    condition = alltrue([
      for db in values(var.enterprisememory_databases) :
      !try(db.url_safe_password, false) ||
      try(db.db_password, "") == "" ||
      can(regex("^[A-Za-z0-9_-]+$", db.db_password))
    ])
    error_message = "enterprisememory_databases entries with url_safe_password = true must use a db_password containing only letters, digits, '-' or '_' (no '!', '@', '#', '$', '%', '&', '+', '=' or other URL-reserved characters)."
  }

  # Ensures any explicitly supplied db_password begins with an alphanumeric
  # character. Auto-generated passwords already enforce this via the
  # random_string prefix in enterprisememory-db.tf; this validation extends
  # the same rule to caller-supplied values so downstream consumers never
  # have to handle a password that starts with a special character.
  validation {
    condition = alltrue([
      for db in values(var.enterprisememory_databases) :
      try(db.db_password, "") == "" ||
      can(regex("^[A-Za-z0-9]", db.db_password))
    ])
    error_message = "enterprisememory_databases db_password values must start with an alphanumeric character (A-Z, a-z, or 0-9)."
  }
}

variable "aurora_endpoint" {
  description = "Aurora PostgreSQL endpoint"
  type        = string
}

variable "postgresql_admin_user" {
  description = "PostgreSQL admin user for creating databases and users"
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

variable "db_init_job_ttl_seconds" {
  description = "Time to live for completed jobs (in seconds)"
  type        = number
  default     = 300
}

# -----------------------------------------------------------------------------
# Tagging
# -----------------------------------------------------------------------------

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}


variable "enterprisememory_namespace" {
  description = "Kubernetes namespace for Enterprise Memory"
  type        = string
  default     = "enterprise-memory"
}

# =============================================================================
# Neptune Analytics Configuration
# =============================================================================

variable "vpc_id" {
  description = "VPC ID for Neptune Analytics Graph"
  type        = string
  default     = ""
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for Neptune Analytics Graph (requires 2 subnets)"
  type        = list(string)
  default     = []
}

variable "eks_cluster_security_group_id" {
  description = "EKS cluster security group ID for Neptune Analytics ingress rules"
  type        = string
  default     = ""
}

variable "neptune_endpoint_recreate_date" {
  description = "Bump this date (YYYY-MM-DD) to force Neptune private graph endpoint recreation"
  type        = string
  default     = "2026-07-10"
}