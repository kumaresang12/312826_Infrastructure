# =============================================================================
# Variables for Canvas Submodule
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
  description = "Prefix used for Canvas Keycloak role/group naming"
  type        = string
  default     = "312826-RIAI"
}

variable "keycloak_name_env_code" {
  description = "Environment code segment used in Canvas Keycloak role/group names"
  # Default "N" represents the neutral/non-production environment code when no specific code is provided.
  type    = string
  default = "N"
}

variable "oidc_identity_provider_alias" {
  description = "Alias of external OIDC identity provider configured in Keycloak"
  type        = string
  default     = "accenture-oidc"
}

variable "oidc_identity_provider_mapper_sync_mode" {
  description = "Sync mode applied by Canvas identity provider mappers"
  type        = string
  default     = "FORCE"
}

variable "enable_oidc_role_mappers" {
  description = "Whether to create Canvas identity provider mappers"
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

variable "pkce_code_challenge_method" {
  description = "PKCE code challenge method for canvas-web client (empty or S256)"
  type        = string
  default     = ""
}

variable "keycloak_client_id" {
  description = "Keycloak client ID for Canvas"
  type        = string
  default     = "canvas-web-core"
}

variable "keycloak_client_id_backend" {
  description = "Keycloak client ID for Canvas Backend"
  type        = string
  default     = "canvas-backend-core"
}

# -----------------------------------------------------------------------------
# URL Configuration
# -----------------------------------------------------------------------------

variable "domain_name" {
  description = "Base domain name"
  type        = string
  default     = ""
}

variable "canvas_path" {
  description = "URL path for Canvas"
  type        = string
  default     = "/riai/canvas"
}

variable "environment_base_url" {
  description = "Base URL for the environment (e.g., https://devops18.riai.rockwellautomation.com)"
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# IRSA Configuration
# -----------------------------------------------------------------------------

variable "enable_irsa" {
  description = "Enable IRSA (IAM Roles for Service Accounts) for the Canvas backend. Requires EKS OIDC provider SSM parameters to be populated by the Foundation pipeline."
  type        = bool
  default     = false
}

variable "canvas_namespace" {
  description = "Kubernetes namespace where the Canvas backend runs (used to scope the IRSA trust policy)"
  type        = string
  default     = "canvas"
}

variable "canvas_service_account_name" {
  description = "Kubernetes service account name for the Canvas backend (used in the IRSA trust policy). The service account itself is created by the application pipeline."
  type        = string
  default     = "canvas-backend"
}

# =============================================================================
# Canvas Module Aurora Database Configuration
# =============================================================================

variable "canvas_db_namespace" {
  description = "Kubernetes namespace where the Canvas DB runs (used to scope the IRSA trust policy)"
  type        = string
  default     = "canvas-db"
}

variable "canvas_databases" {
  description = <<-EOT
    Canvas databases to initialize. Key is a logical identifier; value defines
    database, user, schema, and optional password.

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
    condition     = alltrue([for db in values(var.canvas_databases) : try(db.db_password, "") == "" || !strcontains(try(db.db_password, ""), "'")])
    error_message = "canvas_databases db_password values must not contain single quotes."
  }

  validation {
    condition = alltrue([
      for db in values(var.canvas_databases) :
      !try(db.url_safe_password, false) ||
      try(db.db_password, "") == "" ||
      can(regex("^[A-Za-z0-9_-]+$", db.db_password))
    ])
    error_message = "canvas_databases entries with url_safe_password = true must use a db_password containing only letters, digits, '-' or '_' (no '!', '@', '#', '$', '%', '&', '+', '=' or other URL-reserved characters)."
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
# Codegen-Apps Configuration (ECS Fargate substrate for user-provided apps)
# See canvas-codegen.tf.
# -----------------------------------------------------------------------------

variable "enable_codegen_apps" {
  description = "Enable the ECS Fargate substrate that hosts user-provided codegen apps. Defaults to true so Canvas-enabled envs get the substrate; set to false to deploy Canvas (Keycloak/S3) without it."
  type        = bool
  default     = true
}

variable "agent_sandbox_cluster_name_override" {
  description = "Explicit EKS cluster name for the agent sandbox substrate. Use to point at a shared cross-environment cluster. Overrides primary and dedicated defaults. Leave empty to use derived name."
  type        = string
  default     = ""
}

variable "agent_cluster_name" {
  description = "EKS cluster name to provision the agent substrate on. Defaults to the primary cluster for the environment."
  type        = string
}

variable "enable_agent_substrate" {
  description = "Enable the Canvas agent substrate (namespace + shared secret) on the target EKS cluster. Defaults to false."
  type        = bool
  default     = false
}

variable "trust_level" {
  description = "Agent tier to provision: 'sandbox' or 'production'. Determines namespace name and SSM output path."
  type        = string
  default     = "sandbox"

  validation {
    condition     = contains(["sandbox", "production"], var.trust_level)
    error_message = "trust_level must be 'sandbox' or 'production'."
  }
}

variable "enable_agent_tavily" {
  description = "Read Tavily API key from SSM and include it in agent-secrets. Set false for environments where the SSM parameter does not exist."
  type        = bool
  default     = false
}

variable "agent_parallel_api_key" {
  description = "Parallel AI API key for agent web search. Passed as a secret variable (GitHub Secret source) — not stored in SSM."
  type        = string
  sensitive   = true
  default     = ""
}

variable "codegen_apps_base_domain" {
  description = "Base domain for codegen-app host names. Pipelines compose <app>-<user>.<base-domain>. Passed from parent products module, which constructs it with subdomain_name (e.g., 'dev-codegen-apps.rockwellautomation.com')."
  type        = string
  default     = ""
}

variable "codegen_apps_acm_certificate_arn" {
  description = "ACM certificate ARN for the codegen-apps ALB HTTPS listener. Same mechanism as foundation — passed by the products pipeline as -var from a GitHub Environment variable. Required when enable_codegen_apps is true."
  type        = string
  default     = ""
}

variable "codegen_apps_alb_ingress_cidr_blocks" {
  description = "CIDR blocks allowed to reach the codegen-apps ALB on 80/443."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "codegen_apps_log_retention_days" {
  description = "CloudWatch retention (days) for the shared codegen-apps log group."
  type        = number
  default     = 30
}

variable "codegen_apps_enable_fargate_spot" {
  description = "Add FARGATE_SPOT to the cluster's capacity providers (cheaper, can be reclaimed). Default true; suitable for non-prod."
  type        = bool
  default     = true
}

variable "codegen_apps_container_insights" {
  description = "Enable Container Insights on the codegen-apps ECS cluster."
  type        = bool
  default     = true
}

variable "codegen_apps_enable_access_logs" {
  description = "Whether to enable access logs for the codegen-apps ALB."
  type        = bool
  default     = false
}

variable "codegen_apps_access_logs_bucket" {
  description = "S3 bucket name for codegen-apps ALB access logs. Required when codegen_apps_enable_access_logs is true."
  type        = string
  default     = ""
}

variable "codegen_apps_access_logs_prefix" {
  description = "S3 bucket prefix for codegen-apps ALB access logs. Defaults to 'codegen-apps/$${environment_name}'."
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# WAF Configuration
# -----------------------------------------------------------------------------

variable "codegen_apps_enable_waf" {
  description = "Enable AWS WAF for the codegen-apps ALB in monitoring (count-only) mode."
  type        = bool
  default     = false
}

variable "codegen_apps_waf_log_retention_days" {
  description = "CloudWatch log retention for codegen-apps WAF logs in days."
  type        = number
  default     = 30
}

# -----------------------------------------------------------------------------
# Tagging
# -----------------------------------------------------------------------------

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Security Headers Configuration
# =============================================================================
# These headers are applied to ALL ALB responses (2XX, 3XX, 4XX, 5XX).
# They guide the browser in enforcing security controls and mitigating risks
# such as XSS, clickjacking, and data leakage.
#
# Note: Referrer-Policy and Cache-Control are NOT supported as native ALB
# listener attributes. These must be configured at the NGINX/application layer.
# =============================================================================

variable "strict_transport_security_header" {
  description = "Value for the Strict-Transport-Security header (HSTS)"
  type        = string
  default     = "max-age=31536000; includeSubDomains; preload"
}

variable "x_content_type_options_header" {
  description = "Value for the X-Content-Type-Options header. Only valid value is 'nosniff'"
  type        = string
  default     = "nosniff"
}

variable "x_frame_options_header" {
  description = "Value for the X-Frame-Options header. Valid values: DENY, SAMEORIGIN, or ALLOW-FROM https://example.com"
  type        = string
  default     = "SAMEORIGIN"
}

variable "content_security_policy_header" {
  description = "Value for the Content-Security-Policy header. This baseline is intentionally permissive to avoid breaking UIs. Applications should override with stricter policies via NGINX annotations or app-level config."
  type        = string
  default     = "default-src 'self' 'unsafe-inline' 'unsafe-eval'; script-src 'self' 'unsafe-inline' 'unsafe-eval' https://js-cdn.dynatrace.com; img-src * data: blob:; font-src * data:; connect-src *; style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; frame-ancestors 'self'"
}

variable "server_header_enabled" {
  description = "Whether to include the Server header in responses. Set to false to suppress server identity."
  type        = bool
  default     = false
}