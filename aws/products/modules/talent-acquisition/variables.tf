# =============================================================================
# Variables for Talent Acquisition Submodule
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
  description = "Prefix used for Talent Acquisition Keycloak role/group naming"
  type        = string
  default     = "312826-RIAI"
}

variable "keycloak_name_env_code" {
  description = "Environment code segment used in Talent Acquisition Keycloak role/group names"
  type        = string
  default     = "N"
}

variable "oidc_identity_provider_alias" {
  description = "Alias of external OIDC identity provider configured in Keycloak"
  type        = string
  default     = "accenture-oidc"
}

variable "oidc_identity_provider_mapper_sync_mode" {
  description = "Sync mode applied by Talent Acquisition identity provider mappers"
  type        = string
  default     = "FORCE"
}

variable "enable_oidc_role_mappers" {
  description = "Whether to create Talent Acquisition identity provider mappers"
  type        = bool
  default     = true
}

variable "enable_granular_env_access" {
  description = "Whether to enable granular environment access control via authorized_idp realm role"
  type        = bool
  default     = false
}

variable "keycloak_default_group_mode" {
  description = "Default group mode: 'restricted' creates new groups with only client roles (only when enable_granular_env_access is true); 'permissive' uses the existing groups"
  type        = string
  default     = "restricted"
}

variable "enable_canvas_integration" {
  description = "Whether to integrate Canvas client roles into Talent Acquisition groups (only set to true if Canvas is deployed in this environment)"
  type        = bool
  default     = false
}

variable "canvas_web_manager_role_id" {
  description = "Keycloak role ID for canvas-web-core manager (sourced from Canvas module output)"
  type        = string
  default     = null
}

variable "canvas_web_viewer_role_id" {
  description = "Keycloak role ID for canvas-web-core viewer (sourced from Canvas module output)"
  type        = string
  default     = null
}

variable "canvas_backend_manager_role_id" {
  description = "Keycloak role ID for canvas-backend-core manager (sourced from Canvas module output)"
  type        = string
  default     = null
}

variable "canvas_backend_viewer_role_id" {
  description = "Keycloak role ID for canvas-backend-core viewer (sourced from Canvas module output)"
  type        = string
  default     = null
}

variable "keycloak_client_id" {
  description = "Keycloak client ID for Talent Acquisition"
  type        = string
  default     = "talent-acquisition-web-core"
}

variable "keycloak_client_id_backend" {
  description = "Keycloak client ID for Talent Acquisition Backend"
  type        = string
  default     = "talent-acquisition-backend-core"
}

# -----------------------------------------------------------------------------
# IRSA Configuration
# -----------------------------------------------------------------------------

variable "talent_acquisition_namespace" {
  description = "Kubernetes namespace where talent-acquisition pods run"
  type        = string
  default     = "talent-acquisition"
}

variable "talent_acquisition_service_account_name" {
  description = "Kubernetes service account name for talent-acquisition IRSA"
  type        = string
  default     = "sa"
}

# -----------------------------------------------------------------------------
# URL Configuration
# -----------------------------------------------------------------------------

variable "domain_name" {
  description = "Base domain name"
  type        = string
  default     = ""
}

variable "talent_acquisition_path" {
  description = "URL path for Talent Acquisition"
  type        = string
  default     = "/riai/talent-acquisition"
}

variable "environment_base_url" {
  description = "Base URL for the environment (e.g., https://devops18.riai.rockwellautomation.com)"
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# Talent Acquisition Database Configuration
# -----------------------------------------------------------------------------

variable "talent_acquisition_db_namespace" {
  description = "Kubernetes namespace for Talent Acquisition DB"
  type        = string
  default     = "talent-acquisition-db"
}

variable "talent_acquisition_databases" {
  description = "Talent Acquisition databases to initialize. Key is a logical identifier; value defines database, user, schema, and optional password."
  type = map(object({
    database_name = string
    db_user       = string
    db_schema     = string
    db_password   = optional(string, "")
  }))
  default = {}

  validation {
    condition     = alltrue([for db in values(var.talent_acquisition_databases) : try(db.db_password, "") == "" || !strcontains(try(db.db_password, ""), "'")])
    error_message = "talent_acquisition_databases db_password values must not contain single quotes."
  }
}

variable "aurora_endpoint" {
  description = "Aurora PostgreSQL endpoint"
  type        = string
  default     = ""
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
  default     = ""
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
