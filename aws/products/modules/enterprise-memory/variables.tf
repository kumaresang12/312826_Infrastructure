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
  description = "Enterprise Memory databases to initialize. Key is a logical identifier; value defines database, user, schema, and optional password."
  type = map(object({
    database_name = string
    db_user       = string
    db_schema     = string
    db_password   = optional(string, "")
  }))
  default = {}

  validation {
    condition     = alltrue([for db in values(var.enterprisememory_databases) : try(db.db_password, "") == "" || !strcontains(try(db.db_password, ""), "'")])
    error_message = "enterprisememory_databases db_password values must not contain single quotes."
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

# =============================================================================
# Cognee IRSA Configuration
# =============================================================================

variable "enable_cognee_irsa" {
  description = "Enable IRSA (IAM Roles for Service Accounts) for the Cognee backend in the enterprise-memory-cognee namespace"
  type        = bool
  default     = false
}