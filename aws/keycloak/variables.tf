# =============================================================================
# AWS Configuration
# =============================================================================

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment_name" {
  description = "Environment name used for SSM parameter paths (e.g., devops18, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, staging, production)"
  type        = string
  default     = "sandbox"
}

# Note: eks_cluster_name is now read from SSM via ssm-inputs.tf
# The variable below is kept for backward compatibility but deprecated
variable "eks_cluster_name" {
  description = "DEPRECATED: EKS Cluster name - now read from SSM. Keep empty to use SSM."
  type        = string
  default     = ""
}

# =============================================================================
# Keycloak Configuration
# =============================================================================

variable "keycloak_namespace" {
  description = "Kubernetes namespace for Keycloak"
  type        = string
  default     = "keycloak"
}

variable "keycloak_service_port" {
  description = "Keycloak service port"
  type        = number
  default     = 8080
}

variable "keycloak_replicas" {
  description = "Number of Keycloak replicas"
  type        = number
  default     = 1
}

# =============================================================================
# Keycloak Resource Configuration
# =============================================================================

variable "keycloak_cpu_request" {
  description = "CPU request for Keycloak pods"
  type        = string
  default     = "500m"
}

variable "keycloak_cpu_limit" {
  description = "CPU limit for Keycloak pods"
  type        = string
  default     = "2"
}

variable "keycloak_memory_request" {
  description = "Memory request for Keycloak pods"
  type        = string
  default     = "1Gi"
}

variable "keycloak_memory_limit" {
  description = "Memory limit for Keycloak pods"
  type        = string
  default     = "2Gi"
}

variable "keycloak_log_level" {
  description = "Keycloak log level (DEBUG, INFO, WARN, ERROR)"
  type        = string
  default     = "INFO"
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
  description = "Aurora PostgreSQL endpoint for Keycloak database (only used if use_aurora_ssm is false)"
  type        = string
  default     = ""
}

variable "postgresql_user" {
  description = "PostgreSQL admin user"
  type        = string
  default     = "admincoe"
}

variable "postgresql_password" {
  description = "PostgreSQL admin password"
  type        = string
  sensitive   = true
}

# =============================================================================
# Keycloak Admin Configuration
# =============================================================================

variable "keycloak_admin_user" {
  description = "Keycloak admin username"
  type        = string
  default     = "admin"
}

variable "keycloak_admin_password" {
  description = "Keycloak admin password"
  type        = string
  sensitive   = true
}

# =============================================================================
# Keycloak Client/Realm Configuration
# =============================================================================

variable "client_alias" {
  description = "Client alias for Keycloak realm"
  type        = string
}

variable "client_display_name" {
  description = "Client Display Name for Keycloak realm"
  type        = string
  default     = ""
}

# =============================================================================
# SMTP Configuration
# =============================================================================

variable "smtp_host" {
  description = "SMTP server host for email notifications"
  type        = string
  default     = ""
}

variable "smtp_port" {
  description = "SMTP server port"
  type        = string
  default     = "587"
}

variable "smtp_from" {
  description = "SMTP from email address"
  type        = string
  default     = "noreply@example.com"
}

variable "smtp_user" {
  description = "SMTP user for authentication"
  type        = string
  default     = ""
}

variable "smtp_password" {
  description = "SMTP password for authentication"
  type        = string
  default     = ""
  sensitive   = true
}

# =============================================================================
# ALB Integration (read from SSM but can be overridden)
# =============================================================================

variable "enable_alb_integration" {
  description = "Enable ALB integration (listener rule, target group). Set to false if ALB is not yet deployed."
  type        = bool
  default     = true
}

variable "alb_https_listener_arn" {
  description = "DEPRECATED: ARN of the ALB HTTPS listener - now read from SSM"
  type        = string
  default     = ""
}

variable "autoscaling_group_name" {
  description = "DEPRECATED: Name of the EKS node group autoscaling group - now read from SSM"
  type        = string
  default     = ""
}

variable "vpc_id" {
  description = "DEPRECATED: VPC ID - now read from SSM"
  type        = string
  default     = ""
}

variable "keycloak_health_check_path" {
  description = "Health check path for Keycloak target group"
  type        = string
  default     = "/keycloak/realms/master"
}

variable "keycloak_health_check_interval" {
  description = "Health check interval in seconds"
  type        = number
  default     = 30
}

variable "keycloak_health_check_timeout" {
  description = "Health check timeout in seconds"
  type        = number
  default     = 5
}

variable "alb_listener_rule_priority" {
  description = "Priority for the Keycloak ALB listener rule"
  type        = number
  default     = 100
}

# =============================================================================
# Tagging Configuration
# =============================================================================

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

variable "tags" {
  description = "Additional tags to apply to resources (merged with common_tags)"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Dynamic URL Configuration
# =============================================================================
# These variables enable dynamic URL construction for Keycloak.
# URLs are derived using the pattern: https://{environment_name}.{domain_name}/keycloak
# Example: https://devops18.app-coe.com/keycloak
# =============================================================================

variable "domain_name" {
  description = "Base domain name for URL construction. If not provided, reads from SSM."
  type        = string
  default     = ""
}

variable "use_ssm_domain" {
  description = "Whether to read domain_name from SSM Parameter Store"
  type        = bool
  default     = true
}

variable "use_ssm_subdomain" {
  description = "Whether to read subdomain_name from SSM Parameter Store (for Blue-Green deployments where subdomain differs from environment name). Defaults to false for backward compatibility."
  type        = bool
  default     = false
}

variable "enable_https" {
  description = "Whether to use HTTPS for derived URLs"
  type        = bool
  default     = true
}

# =============================================================================
# External OIDC Identity Provider Configuration
# =============================================================================

variable "sso_oidc_provider_id" {
  description = "Microsoft Entra tenant/directory ID used to build OIDC endpoint URLs"
  type        = string
  default     = "a1b2c3d4-1a2b-4c3d-9e8f-1234abcd5678"
}

variable "oidc_identity_provider_alias" {
  description = "Alias for external OIDC identity provider in Keycloak"
  type        = string
  default     = "accenture-oidc"
}

variable "oidc_identity_provider_display_name" {
  description = "Display name for external OIDC identity provider in Keycloak"
  type        = string
  default     = "Accenture ESO"
}

variable "oidc_identity_provider_client_id" {
  description = "OIDC application client ID for external identity provider"
  type        = string 
  default     = "0f9e8d7c-6b5a-4321-a1b2-c3d4e5f67890"
}

variable "oidc_identity_provider_client_secret" {
  description = "OIDC application client secret for external identity provider"
  type        = string
  default     = "provider-client-secret-placeholder"
  sensitive   = true
}

variable "oidc_identity_provider_sync_mode" {
  description = "Keycloak identity provider sync mode (e.g., IMPORT, FORCE, LEGACY)"
  type        = string
  default     = "IMPORT"
}

variable "oidc_identity_provider_client_auth_method" {
  description = "Client authentication method used at OIDC token endpoint"
  type        = string
  default     = "client_secret_post"
}

variable "oidc_identity_provider_scopes" {
  description = "Additional scopes to request from the OIDC provider"
  type        = string
  default     = "access_as_user"
}

# =============================================================================
# IAM Groups Configuration (RIAI-8278)
# =============================================================================

variable "oidc_access_claim_value" {
  description = "The Entra ID role claim value that grants environment access (e.g. 'riai-access'). Both riai-access-group-mapper and riai-default-group-mapper match against this claim."
  type        = string
  default     = "riai-access"
}

variable "enable_granular_env_access" {
  description = "Whether to create the granular environment IDP login flow (authorized_idp realm role + deny-if-no-env-access post-login flow). Set to false for environments that do not restrict login via IDP group membership."
  type        = bool
  default     = false
}

